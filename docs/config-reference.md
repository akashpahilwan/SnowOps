# Config Reference

Column-by-column reference for every file in `config/`. All CSVs share conventions:

- `key` — unique lowercase identifier; becomes the Terraform resource key. For env-scoped things, prefix with the env (`dev_...`); for schema-scoped things use `<db>__<schema>__<name>`.
- Multi-value cells are **pipe-separated**: `RAW|STAGING|ITG`.
- `is_active` — `true`/`false`. Flipping to `false` drops/revokes the resource on the next apply.
- Names are auto-uppercased by `sync_config.py`; comments are passed through as-is.

Prefer Excel? Put a `config/snowops_config.xlsx` with sheets `Databases`, `Warehouses`, `Roles`, `UserRoles`, `StorageIntegrations`, `NetworkRules`, `ExternalAccessIntegrations` (same columns as the CSVs) — `sync_config.py` auto-detects it.

## `databases.csv`

| Column | Example | Notes |
|---|---|---|
| `key` | `dev_db` | |
| `name` | `DEV_DB` | |
| `comment` | `Development database` | |
| `is_active` | `true` | |

Every active database automatically gets the five schemas: RAW, STAGING, ITG, EDW, CNS.

## `warehouses.csv`

| Column | Example | Notes |
|---|---|---|
| `key` | `dev_wh` | |
| `name` | `DEV_WH` | |
| `size` | `X-SMALL` | Any Snowflake size |
| `auto_suspend` | `60` | Seconds idle before suspend |
| `comment` | `Development warehouse` | |
| `is_active` | `true` | |

## `roles.csv`

| Column | Example | Notes |
|---|---|---|
| `key` | `dev_developer` | |
| `name` | `DEV_DEVELOPER` | |
| `comment` | `Developer for DEV` | |
| `database` | `DEV_DB` | Database the role gets USAGE on |
| `warehouse` | `DEV_WH` | Warehouse the role gets USAGE on |
| `grant_template` | `DEVELOPER` | `ADMIN` / `DEVELOPER` / `SVC` / `READER` — see [RBAC guide](rbac.md#grant-templates) |
| `schemas` | `RAW\|STAGING\|ITG\|EDW\|CNS` | Schemas the template's grants apply to |
| `inherits_from` | `DEV_READER` | Roles granted TO this role (pipe-separated, blank ok) |
| `is_active` | `true` | |

## `user_roles.csv`

| Column | Example | Notes |
|---|---|---|
| `key` | `dev_akash_developer` | |
| `username` | `AKASH_PAHILWAN` | Must already exist in Snowflake |
| `role_name` | `DEV_DEVELOPER` | |
| `is_active` | `true` | `false` = revoke |

## `storage_integrations.csv`

| Column | Example | Notes |
|---|---|---|
| `key` | `azure_blob_int` | |
| `name` | `AZURE_BLOB_INTEGRATION` | |
| `provider` | `AZURE` | `AZURE` / `S3` / `GCS` |
| `azure_tenant_id` | `72f988bf-...` | Azure only; blank otherwise |
| `allowed_locations` | `azure://acct.blob.core.windows.net/raw/\|azure://.../staging/` | |
| `granted_to_roles` | `DEV_DEVELOPER\|DEV_SVC` | Roles that get USAGE |
| `comment` | | |
| `is_active` | `true` | |

After first apply: `DESC INTEGRATION <name>` in Snowflake, then grant the reported service principal access on the storage account in Azure IAM.

## `network_rules.csv`

| Column | Example | Notes |
|---|---|---|
| `key` | `dev_openai_rule` | |
| `name` | `OPENAI_NETWORK_RULE` | |
| `database` / `schema` | `DEV_DB` / `RAW` | Network rules are schema-scoped |
| `type` | `HOST_PORT` | `HOST_PORT` / `IPV4` / `PRIVATE_HOST_PORT` |
| `mode` | `EGRESS` | `EGRESS` (outbound) / `INGRESS` |
| `value_list` | `api.openai.com:443` | Pipe-separated |
| `comment` | | |
| `is_active` | `true` | |

## `external_access_integrations.csv`

| Column | Example | Notes |
|---|---|---|
| `key` | `dev_openai_access_int` | |
| `name` | `DEV_OPENAI_ACCESS_INTEGRATION` | |
| `allowed_network_rules` | `DEV_DB.RAW.OPENAI_NETWORK_RULE` | Fully-qualified, pipe-separated |
| `granted_to_roles` | `DEV_DEVELOPER\|DEV_SVC` | Roles that may use it in UDFs/procs |
| `comment` | | |
| `is_active` | `true` | |

## `stages.csv`

Reference copy for stage definitions — the deployed source of truth is `resources/stages.json` (stages deploy with the **objects** stack, not RBAC).

| Column | Example | Notes |
|---|---|---|
| `key` | `dev_db__raw__azure_stage` | |
| `name` | `AZURE_RAW_STAGE` | |
| `database` / `schema` | `DEV_DB` / `RAW` | |
| `stage_type` | `EXTERNAL` | `EXTERNAL` / `INTERNAL` |
| `url` | `azure://acct.blob.core.windows.net/raw/` | External only |
| `storage_integration` | `AZURE_BLOB_INTEGRATION` | External only; must exist first |
| `comment` | | |
| `is_active` | `true` | |

## Object manifests (`resources/*.json`)

These are hand-edited JSON, not CSV-generated. Full field documentation with worked examples lives in [Deploying objects](objects.md).

| Manifest | Body files | Deployed by |
|---|---|---|
| `tables.json` | `tables/*.json` | Terraform (objects stack) |
| `views.json` (`views` + `m_views`) | `views/view/*.sql`, `views/materialized/*.sql` | Terraform |
| `procedures.json` | `procedures/*.sql` | Terraform |
| `functions.json` (`p_functions`) | `functions/*.py` | Terraform |
| `stages.json` | — (manifest only) | Terraform |
| `tasks.json` | `tasks/*.sql` | `deploy_tasks.py` |
