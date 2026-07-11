# Architecture

## The one-paragraph version

SnowOps manages an entire Snowflake estate as code. Humans edit **CSV files** (or an Excel workbook); a Python script converts them to **JSON manifests**; **Terraform** reads the manifests and makes Snowflake match. Data objects (tables, views, procedures) follow the same idea with JSON manifests plus SQL/Python body files. GitHub Actions runs the whole chain on every push, and git history becomes a complete audit log of every schema change, role grant, and user assignment.

```
config/*.csv ──► sync_config.py ──► resources/**/*.json ──► Terraform ──► Snowflake
 (you edit)       (CI runs it)       (committed to git)      (CI runs it)
```

## Two Terraform stacks

The repo deliberately splits into two independent stacks with separate state files:

| | RBAC stack | Objects stack |
|---|---|---|
| Location | `terraform/rbac/` | repo root (`main.tf`, `local.tf`) |
| Creates | Databases, schemas, warehouses, roles, grants, users↔roles, integrations, network rules | Tables, views, materialized views, procedures, functions, stages |
| Runs as | `SYSADMIN` (hardcoded) | `SF_ROLE` variable (SYSADMIN in CI) |
| State key | `snowflake/rbac/terraform.tfstate` | `snowflake/objects/terraform.tfstate` |
| Workflow | `rbac.yml` | `objects.yml` |
| Scope | **All three environments at once** | One environment per run (branch decides) |

Why the split? Infrastructure (databases, roles) changes rarely and affects every environment simultaneously — one apply creates DEV_DB, QA_DB, and PROD_DB together. Objects change constantly and promote gradually — a new table lands in DEV first, then QA, then PROD as the change merges through branches.

Tasks are the one exception: Snowflake tasks are deployed by `deploy_tasks.py` (plain Python, no Terraform) because tasks need a SUSPEND → DROP → CREATE → RESUME cycle that Terraform handles poorly.

## Schema layers

Every database gets the same five schemas, forming a standard medallion-style flow:

```
RAW ──► STAGING ──► ITG ──► EDW ──► CNS
```

| Schema | Role in the pipeline | Example objects in this repo |
|---|---|---|
| `RAW` | Landing zone — source data as-is | `EMPLOYEES`, `LOAD_EMPLOYEES` proc, `AZURE_RAW_STAGE` |
| `STAGING` | Cleansed — deduped, typed, soft-delete flags | `EMPLOYEES`, `TRANSFORM_EMPLOYEES` proc |
| `ITG` | Integration — business logic, derived fields | `EMPLOYEES`, `VW_ACTIVE_EMPLOYEES`, `UDF_GET_SALARY_BAND` |
| `EDW` | Warehouse — star schema facts and dimensions | `DIM_EMPLOYEES`, `FACT_PAYROLL`, `MV_DEPT_HEADCOUNT` |
| `CNS` | Consumption — what analysts and BI tools see | `VW_EMPLOYEE_SUMMARY`, `REFRESH_EMPLOYEE_SUMMARY` task |

The RBAC model is built around these layers: DEVELOPER works across all five, READER only ever sees CNS.

## Environments and branches

| Branch | Environment | Database | Warehouse | Deploy role (objects) |
|---|---|---|---|---|
| `dev` | DEV | `DEV_DB` | `DEV_WH` (X-Small) | `DEV_SVC` |
| `qa` | QA | `QA_DB` | `QA_WH` (X-Small) | `QA_SVC` |
| `main` | PROD | `PROD_DB` | `PROD_WH` (Small) | `PROD_SVC` |

Promotion is just merging: `dev → qa → main`. The same manifest files deploy to each environment as they move through branches.

## The `is_active` gate

Every entry in every manifest carries an `is_active` flag. It's the single mechanism for lifecycle management:

| State | Effect on next apply |
|---|---|
| `true` | Resource is managed — created if missing, updated on change |
| `false`, never applied before | Nothing happens |
| `false`, previously applied | Terraform **drops** the resource |

This means deletion is a one-character change with a full git trail, not an ad-hoc `DROP` statement someone ran in a worksheet.

## The `_SNOWFLAKE_ENV` column

Every table Terraform creates gets an extra column appended automatically:

```sql
_SNOWFLAKE_ENV VARCHAR(10) DEFAULT '<DEV|QA|PROD>'
```

Rows are stamped with the environment they were loaded in — useful for debugging cross-environment data copies and validating promotion.

## Repository map

```
SnowOps/
├── config/                       ← EDIT: CSV source of truth for infrastructure
├── resources/
│   ├── infrastructure/           ← GENERATED: JSON manifests (sync_config.py output)
│   ├── *.json                    ← EDIT: object manifests (tables, views, procs, fns, tasks, stages)
│   ├── tables/*.json             ← EDIT: column definitions
│   ├── views/view/*.sql          ← EDIT: view SELECT statements
│   ├── views/materialized/*.sql  ← EDIT: materialized view SELECTs
│   ├── procedures/*.sql          ← EDIT: procedure bodies
│   ├── functions/*.py            ← EDIT: UDF bodies
│   └── tasks/*.sql               ← EDIT: task bodies
├── terraform/rbac/               ← RBAC stack (all environments)
├── main.tf / local.tf / ...      ← Objects stack (one environment per run)
├── sync_config.py                ← CSV/Excel → JSON converter
├── deploy_tasks.py               ← Task deployer (topological sort + JWT auth)
└── .github/workflows/            ← rbac.yml + objects.yml
```

Rule of thumb: **you edit `config/` and `resources/`; Terraform and the scripts touch everything else.**

## Authentication

Everything authenticates to Snowflake as the `TF_DEPLOYER` service user with JWT key-pair auth — no passwords anywhere in the repo, CI, or state. The private key and passphrase live only in GitHub Secrets (and your local machine for local runs). See [Getting started](getting-started.md#step-1--generate-a-jwt-key-pair).

## Example data flow (what ships in the repo)

```
Azure Blob (raw files)
      │  via AZURE_RAW_STAGE + AZURE_BLOB_INTEGRATION
      ▼
RAW.EMPLOYEES ──LOAD_EMPLOYEES──► EDW.DIM_EMPLOYEES ◄──joins── EDW.FACT_PAYROLL
      │                                 │
      │ TRANSFORM_EMPLOYEES             ├──► EDW.MV_DEPT_HEADCOUNT (materialized)
      ▼                                 ├──► EDW.VW_PAYROLL_SUMMARY
STAGING.EMPLOYEES                       └──► CNS.VW_EMPLOYEE_SUMMARY ◄── READER roles
      │                                             ▲
      └──► ITG.VW_ACTIVE_EMPLOYEES                  │
           (uses UDF_MASK_EMAIL)         CNS.REFRESH_EMPLOYEE_SUMMARY (task, 6am ET Mon–Fri)
```

## Further reading

- [RBAC guide](rbac.md) — how roles, grants, and user assignments work
- [Deploying objects](objects.md) — worked examples for every object type
- [CI/CD pipelines](cicd.md) — what each workflow does step by step
