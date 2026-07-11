# SnowOps — project context

Portfolio repo showcasing Snowflake IaC + CI/CD. Built July 2026. Owner: Akash Pahilwan (Snowflake org: `IVUTLPR`).

## Architecture (settled decisions — don't relitigate)

- **Two Terraform stacks, separate state:**
  - `terraform/rbac/` — DBs, schemas (RAW/STAGING/ITG/EDW/CNS), warehouses, roles, grants, user↔role assignments, storage integrations, network rules, MASTER_READER. Deploys **all 3 envs in one apply**. Runs as SYSADMIN.
  - Repo root (`main.tf`) — tables, views, m_views, procedures, functions, stages. **One env per run**, branch decides (dev/qa/main → DEV/QA/PROD).
- **Tasks** are NOT Terraform — `deploy_tasks.py` (topo sort, SUSPEND→DROP→CREATE→RESUME, JWT auth).
- **External access integrations** are also NOT Terraform — `deploy_external_access.py` (provider `~> 2.18` has no external-access resource); reads `resources/infrastructure/external_access_integrations.json`, runs after the RBAC apply (needs its network rules). CREATE INTEGRATION granted to SYSADMIN in `sql/bootstrap/`.
- **Manifest-driven pattern:** `config/*.csv` → `sync_config.py` → `resources/infrastructure/*.json` → Terraform. Object manifests (`resources/*.json` + body files) are hand-edited. `is_active: false` = DROP on next apply.
- **Provider:** `snowflakedb/snowflake ~> 2.18` (v2 resources: `snowflake_account_role`, `snowflake_grant_privileges_to_account_role`, `snowflake_grant_account_role`, `snowflake_grant_ownership`, `snowflake_procedure_sql/_python`, `snowflake_function_python/_sql`).
- **RBAC grant templates** (column in roles.csv): ADMIN (inherits DEVELOPER), DEVELOPER (ALL PRIVILEGES on schemas + OWNERSHIP of future objects — that's how DROP works; Snowflake has no grantable DROP), SVC (USAGE + DML only, deliberately no CREATE/DROP), READER (USAGE + SELECT on ALL schemas of its env DB, existing + future). MASTER_READER aggregates the env readers, so it reads all layers across all envs — intentional owner decision, do not narrow to CNS-only.
- **Auth:** JWT key-pair only (`TF_DEPLOYER` user), no passwords anywhere.
- **CI:** two workflows, fully env-var driven — `TF_VAR_*` for Terraform, `SF_*` for `deploy_tasks.py`, set in one job-level `env:` block. Per-env values come from GitHub environment variables (`vars.SF_ENV/SF_ROLE/SF_WAREHOUSE`); creds from secrets. `environment:` key maps branch → GitHub environment (main → prod).
- **State backend:** Azure Blob — rg `snowops-tfstate-rg`, account `snowopstfstate`, container `tfstate`.
- Every table gets an auto-appended `_SNOWFLAKE_ENV VARCHAR(10)` column stamped DEV/QA/PROD.
- File naming: `<db>__<schema>__<object>` lowercase double-underscore.

## Docs

`docs/` has 7 guides (getting-started, architecture, rbac, objects, cicd, config-reference, troubleshooting); README is a landing page linking to them. Keep docs in sync with any structural change.

## NOT done yet (next steps)

1. **`git init` — this folder is not a git repo yet.** Create GitHub repo `SnowOps`, branches `dev`/`qa`/`main`, push.
2. Azure state backend resources not created yet (`az group create` etc. — commands in docs/getting-started.md Step 3). Azure sub: pay-as-you-go, sub id 22c4cfe3-b378-44a2-af38-4f6658ed9bc1.
3. Snowflake side: `TF_DEPLOYER` user + key pair not created yet.
4. GitHub: secrets + environments (dev/qa/prod) + per-env variables not configured.
5. Placeholders to replace before first apply: `<your-azure-tenant-id>` in `config/storage_integrations.csv` (+ its generated JSON), storage account `snowopssa` in storage_integrations/stages CSVs+JSONs.
6. Nothing has ever been applied to Snowflake — no state exists, breaking changes are free until first deploy.

## Conventions when editing

- Change infra via `config/*.csv`, then run `python sync_config.py` (CI does this automatically; committing regenerated JSON is expected).
- New objects: manifest entry + body file, push to `dev` first.
- `stages.csv` is reference-only; deployed source of truth for stages is `resources/stages.json` (objects stack).
