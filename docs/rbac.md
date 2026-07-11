# RBAC Guide

Everything about roles, grants, integrations, and user assignments — all managed from CSV files in `config/`.

## The role model

Each environment (DEV / QA / PROD) gets four roles, generated from `config/roles.csv`:

```
SYSADMIN (Terraform's own role — owns everything it creates)
│
├── DEV_ADMIN ──inherits──► DEV_DEVELOPER ──inherits──► DEV_READER
│                           DEV_SVC (no inheritance — standalone)
├── QA_ADMIN  ──► QA_DEVELOPER  ──► QA_READER        QA_SVC
├── PROD_ADMIN ──► PROD_DEVELOPER ──► PROD_READER     PROD_SVC
│
└── MASTER_READER ──inherits──► DEV_READER + QA_READER + PROD_READER
```

`MASTER_READER` is generated automatically: any role whose `grant_template` is `READER` gets wired into it. Add a fourth environment and its reader joins MASTER_READER with no extra config.

## Grant templates

The `grant_template` column in `roles.csv` decides the entire privilege set a role receives. There are four:

| Privilege | `ADMIN` | `DEVELOPER` | `SVC` | `READER` |
|---|---|---|---|---|
| Database + warehouse USAGE | ✓ | ✓ | ✓ | ✓ |
| Schema ALL PRIVILEGES (every CREATE type) | via inheritance | ✓ | — | — |
| Schema USAGE | via inheritance | via above | ✓ | ✓ (its schemas only) |
| OWNERSHIP of future tables/views/procs/functions/stages | via inheritance | ✓ | — | — |
| ALL PRIVILEGES on existing tables/views | via inheritance | ✓ | — | — |
| DML (INSERT/UPDATE/DELETE/TRUNCATE) on future tables | via inheritance | via ownership | ✓ | — |
| SELECT on future tables/views | via inheritance | via ownership | ✓ | ✓ (its schemas only) |
| READ/WRITE on future stages | via inheritance | via ownership | ✓ | — |

**Which schemas** a role touches comes from its `schemas` column — by convention DEVELOPER and SVC get all five layers, READER gets `CNS` only.

### Why DEVELOPER gets OWNERSHIP instead of a DROP grant

`DROP` is not a grantable privilege in Snowflake — only an object's **owner** can drop it. So the repo grants DEVELOPER *ownership of future objects*: anything a developer creates in their schemas is automatically owned by the DEVELOPER role, which means they can drop, alter, and re-create it freely.

Objects created by **Terraform** are owned by SYSADMIN, not DEVELOPER. Developers get ALL PRIVILEGES on them (full read/write) but cannot drop them. That's intentional — IaC-managed objects should only be removed by flipping `is_active` to `false`, never by a manual `DROP`.

### Why SVC is deliberately weak

Service accounts (`*_SVC`) run pipelines. They get USAGE + DML + stage READ/WRITE and nothing else: no CREATE, no ownership, no DROP. A compromised or misbehaving pipeline can corrupt rows, but it cannot destroy schema structure.

## How a CSV row becomes 19 Snowflake objects

Take this row in `config/roles.csv`:

```csv
dev_developer,DEV_DEVELOPER,Developer for DEV,DEV_DB,DEV_WH,DEVELOPER,RAW|STAGING|ITG|EDW|CNS,DEV_READER,true
```

**1.** `sync_config.py` turns it into an entry in `resources/infrastructure/roles.json`.

**2.** `terraform/rbac/local.tf` flattens it into iteration maps — one `(role × schema)` entry per schema, one `(role × parent)` entry per inheritance, filtered by grant template.

**3.** `terraform/rbac/main.tf` fans those maps into resources:

| Count | Resource | SQL equivalent |
|---|---|---|
| 1 | `snowflake_account_role` | `CREATE ROLE DEV_DEVELOPER` |
| 1 | `snowflake_grant_account_role` | `GRANT ROLE DEV_READER TO ROLE DEV_DEVELOPER` |
| 1 | grant: database USAGE | `GRANT USAGE ON DATABASE DEV_DB ...` |
| 1 | grant: warehouse USAGE | `GRANT USAGE ON WAREHOUSE DEV_WH ...` |
| 5 | grant: schema ALL PRIVILEGES | `GRANT ALL PRIVILEGES ON SCHEMA DEV_DB.RAW ...` (×5) |
| 5×4 | ownership: future tables/views/procs/functions | `GRANT OWNERSHIP ON FUTURE TABLES IN SCHEMA ...` |
| 5×2 | grant: ALL on existing tables/views | `GRANT ALL PRIVILEGES ON ALL TABLES IN SCHEMA ...` |

One CSV row, zero hand-written grants.

## Common operations

### Add a role

Add a row to `config/roles.csv`. Example — a QA analyst role that can read CNS and EDW:

```csv
qa_analyst,QA_ANALYST,Analyst for QA,QA_DB,QA_WH,READER,CNS|EDW,,true
```

Push to `dev`. Done — the role, USAGE grants, and future SELECT grants on both schemas all deploy.

### Give a user a role (onboarding)

Add a row to `config/user_roles.csv`:

```csv
qa_jane_analyst,JANE_DOE,QA_ANALYST,true
```

> The Snowflake **user** must already exist — Terraform assigns roles, it doesn't create users. User provisioning (passwords, MFA, SSO) stays with USERADMIN or your identity provider.

### Revoke a role (offboarding)

Set `is_active` to `false` on the user's rows in `user_roles.csv` and push. Terraform revokes on the next apply. The git commit is your audit record.

### Remove a role entirely

Set `is_active` to `false` on the role's row in `roles.csv`. Terraform revokes all its grants and drops the role. Deactivate its `user_roles.csv` rows in the same commit to avoid dangling references.

### Change what a role can do

Edit its `grant_template`, `schemas`, or `inherits_from` columns. Terraform computes the exact diff — e.g. changing `DEVELOPER` → `READER` destroys the write grants and creates read-only ones; nothing else moves.

## Integrations (also managed here)

The RBAC stack also owns three account-level resource types, each with its own CSV:

### Storage integrations — `config/storage_integrations.csv`

Connects Snowflake to cloud storage (Azure Blob / S3 / GCS) for external stages. Roles listed in `granted_to_roles` (pipe-separated) get USAGE.

**After the first apply**, one manual step remains: run `DESC INTEGRATION AZURE_BLOB_INTEGRATION` in Snowflake, take the `AZURE_CONSENT_URL` and multi-tenant app name it reports, and grant that service principal *Storage Blob Data Reader* on your storage account in Azure. Terraform can't do this half — it lives in Azure IAM.

### Network rules — `config/network_rules.csv`

Schema-scoped allow-lists for outbound (`EGRESS`) traffic, e.g. `api.openai.com:443`. On their own they do nothing — they exist to be referenced by external access integrations.

### External access integrations — `config/external_access_integrations.csv`

Bundle network rules into something a Python UDF or procedure can use to call external APIs:

```sql
CREATE FUNCTION ... EXTERNAL_ACCESS_INTEGRATIONS = (DEV_OPENAI_ACCESS_INTEGRATION) ...
```

Roles in `granted_to_roles` get USAGE — without it, a developer's UDF can't reference the integration.

## CSV column reference

See the [Config reference](config-reference.md) for the full column-by-column reference of all seven CSVs.

## Who runs all this

The RBAC stack always runs as `SYSADMIN` via the `TF_DEPLOYER` service user (JWT auth). That's the role that owns the databases, warehouses, roles, and Terraform-created objects. See [Architecture → Authentication](architecture.md#authentication).
