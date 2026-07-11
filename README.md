# SnowOps

Snowflake infrastructure-as-code and CI/CD pipeline for object deployments. Manages RBAC across DEV, QA, and PROD environments using Terraform, with automated object deployments via GitHub Actions.

## Architecture

### Schema Layers (per database)

```
RAW  →  STAGING  →  ITG  →  EDW  →  CNS
```

| Schema | Layer | Purpose |
|---|---|---|
| `RAW` | Landing | Source data as-is, no transformation |
| `STAGING` | Cleansed | Deduped, typed, null-handled |
| `ITG` | Intermediary | Business logic, joins, conformed dims |
| `EDW` | Warehouse | Star-schema facts and dimensions |
| `CNS` | Consumption | Aggregated views exposed to consumers |

### RBAC Role Hierarchy

```
SYSADMIN
├── DEV_ADMIN
│   ├── DEV_DEVELOPER   (ALL PRIVILEGES on all schemas in DEV_DB)
│   │   └── DEV_READER  (SELECT on CNS only)
│   └── DEV_SVC         (pipeline service account)
├── QA_ADMIN
│   ├── QA_DEVELOPER
│   │   └── QA_READER
│   └── QA_SVC
├── PROD_ADMIN
│   ├── PROD_DEVELOPER
│   │   └── PROD_READER
│   └── PROD_SVC
└── MASTER_READER       (inherits DEV_READER + QA_READER + PROD_READER)
```

**MASTER_READER** — cross-environment read access to the CNS layer across all three databases.

### Branch → Environment Mapping

| Branch | Environment | Database | Warehouse |
|---|---|---|---|
| `dev` | DEV | DEV_DB | DEV_WH (X-SMALL) |
| `qa` | QA | QA_DB | QA_WH (X-SMALL) |
| `main` | PROD | PROD_DB | PROD_WH (SMALL) |

## Project Structure

```
main.tf                         # Terraform: tables, views, procedures, functions
local.tf                        # Locals: load and filter resource manifests
variables.tf                    # All Snowflake variables
backend.tf                      # Azure Blob Storage remote state
deploy_tasks.py                 # Python: SUSPEND→DROP→CREATE→RESUME tasks
requirements.txt

terraform/
  modules/
    database/                   # DB + 5 schema resources
    warehouse/                  # Warehouse with auto-suspend
    roles/                      # Full RBAC per environment
  environments/
    dev/ qa/ prod/              # Per-env provider + module wiring
  master_reader/                # Cross-env MASTER_READER role

resources/
  tables.json                   # Table manifest (is_active gate)
  tables/<db>__<schema>__<table>.json   # Column definitions
  views.json
  views/view/<db>__<schema>__<view>.sql
  views/materialized/
  procedures.json
  procedures/<db>__<schema>__<proc>.sql
  functions.json
  functions/<db>__<schema>__<fn>.py
  tasks.json
  tasks/<db>__<schema>__<task>.sql

.github/workflows/
  objects.yml                   # Terraform + task deploy on resource changes
  rbac.yml                      # Terraform RBAC deploy on terraform/ changes
```

## Object Deployment Pattern

Every object follows the **manifest + body file** pattern:

**1. Register in the index manifest** (`resources/tables.json`):
```json
"dev_db__raw__employees": {
  "database": "DEV_DB",
  "schema": "RAW",
  "name": "EMPLOYEES",
  "schema_path": "dev_db__raw__employees.json",
  "comment": "Raw employee data",
  "change_tracking": false,
  "is_active": true
}
```

**2. Define the body** (`resources/tables/dev_db__raw__employees.json`):
```json
{
  "table_config": { "primary_key": ["EMPID"] },
  "columns": [
    { "name": "EMPID", "type": "VARCHAR(50)", "nullable": false }
  ]
}
```

**File naming:** `<database>__<schema>__<object_name>` — lowercase, double underscores.

### `is_active` Gate

| State | Effect |
|---|---|
| `true` | Object is managed by Terraform — created if not exists, updated on change |
| `false` (never applied) | No-op — object never created |
| `false` (previously applied) | Terraform plans a `DROP` on next apply |

### Adding a New Object

```bash
# 1. Add entry to the relevant manifest (tables.json / views.json / etc.)
# 2. Add the body file under resources/<type>/
# 3. Push to dev branch → GitHub Actions runs terraform plan + apply
# 4. Promote to qa → merge to qa branch
# 5. Promote to prod → merge to main branch
```

## CI/CD Workflows

### `objects.yml` — triggered on changes to `resources/**`, `main.tf`, `local.tf`
1. Resolves environment from branch name
2. `terraform init / plan / apply` — manages tables, views, procedures, functions
3. `python deploy_tasks.py` — handles Snowflake tasks (SUSPEND → DROP → CREATE → RESUME)

### `rbac.yml` — triggered on changes to `terraform/**`
1. Resolves environment from branch name
2. `terraform init / plan / apply` — manages databases, schemas, warehouses, roles, grants

## GitHub Secrets Required

| Secret | Used by |
|---|---|
| `SF_USERNAME` | Both workflows |
| `SF_PRIVATE_KEY` | Both workflows (JWT auth) |
| `SF_PRIVATE_KEY_PASSPHRASE` | Both workflows |
| `AZ_STA_ACCESS_KEY` | Both workflows (Terraform state backend) |

## Auth: JWT Key Pair

This repo uses Snowflake JWT authentication (more secure than password). To generate a key pair:

```bash
openssl genrsa 2048 | openssl pkcs8 -topk8 -v2 aes256 -inform PEM -out rsa_key.p8
openssl rsa -in rsa_key.p8 -pubout -out rsa_key.pub
```

Register the public key in Snowflake:
```sql
ALTER USER <your_user> SET RSA_PUBLIC_KEY='<paste contents of rsa_key.pub>';
```

Add the private key content and passphrase as GitHub Secrets.
