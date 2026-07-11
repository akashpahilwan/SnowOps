# Troubleshooting & FAQ

## Authentication

### `JWT token is invalid` / `Incoming request with IP ... is not allowed`

The most common failure. Checklist:

1. **Public key registered?** `DESC USER TF_DEPLOYER` — `RSA_PUBLIC_KEY_FP` must show a fingerprint.
2. **Key pasted correctly?** The `ALTER USER ... SET RSA_PUBLIC_KEY` value must have **no** `BEGIN/END` lines and no line breaks. The GitHub secret `SF_PRIVATE_KEY`, by contrast, needs the **complete** `.p8` file including BEGIN/END lines.
3. **Account identifier right?** The connector builds it as `<SF_ORGANIZATION_NAME>-<SF_ACCOUNT_NAME>` (e.g. `IVUTLPR-ab12345`). Wrong org name → JWT audience mismatch.
4. **Passphrase set?** If the key is encrypted, `SF_PRIVATE_KEY_PASSPHRASE` must be present everywhere the key is used.

### `terraform init` fails with a 403 on the backend

`ARM_ACCESS_KEY` is missing or wrong, or the storage account/container in `backend.tf` doesn't exist. Verify with `az storage container list --account-name snowopstfstate`.

## Terraform

### `Error: object already exists`

Something created the object outside Terraform (a worksheet, a previous half-failed run). Either drop it manually in Snowflake, or import it:

```bash
terraform import 'snowflake_table.table["dev_db__raw__employees"]' 'DEV_DB|RAW|EMPLOYEES'
```

### The plan wants to DROP something I didn't touch

Almost always an `is_active: false` somewhere, or a renamed manifest key. Terraform treats a key rename (`dev_db__analytics__x` → `dev_db__edw__x`) as destroy-old + create-new. For tables this loses data — copy it first if it matters.

### `Error acquiring the state lock`

A previous run died holding the lock, or two runs overlapped. Wait for any running job to finish, then:

```bash
terraform force-unlock <lock-id-from-error>
```

### RBAC plan fails on `on_schema` — schema doesn't exist

Ordering: the schema referenced in a grant hasn't been created yet, usually because a database row in `databases.csv` is `is_active: false` while roles still reference it. Activate the database or deactivate the dependent roles.

## sync_config.py

### `Error: config/xxx.csv not found`

Auto-detect chose CSV mode but a CSV is missing — all seven are required in CSV mode. If you meant Excel, ensure `config/snowops_config.xlsx` exists (its presence switches the default to Excel; force with `--csv` / `--excel`).

### My CSV edit didn't reach Snowflake

The chain is CSV → JSON → Terraform. Check each hop:
1. Did `sync_config.py` run? (CI runs it automatically; locally you must run it yourself.)
2. Is the regenerated JSON committed and pushed?
3. Did `rbac.yml` actually trigger? It only watches `config/**`, `resources/infrastructure/**`, `terraform/rbac/**` on `dev`/`qa`/`main`.

## Tasks

### Task deployed but never runs

- It may be **suspended**: check the `suspend_dev/qa/prod` flag for your environment, then `SHOW TASKS IN SCHEMA ...` — `state` should be `started`.
- Chained tasks (`predecessors`) never run unless the **root** task of the chain is resumed.

### `deploy_tasks.py` fails with a KeyError

An `SF_*` environment variable is missing. The script needs: `SF_ORGANIZATION_NAME`, `SF_ACCOUNT_NAME`, `SF_USERNAME`, `SF_PRIVATE_KEY`, `SF_ROLE`, `SF_WAREHOUSE`, `SF_ENV` (and the passphrase if the key is encrypted).

## RBAC behavior questions

### A developer can't drop a table

Expected if the table is **Terraform-managed** — those are owned by SYSADMIN, and only owners can drop in Snowflake. Deactivate it via `is_active: false` instead. Tables the developer created themselves are owned by the DEVELOPER role (future-ownership grant) and can be dropped freely.

### A new table isn't visible to READER

READER's SELECT comes from **future grants** on specific schemas (CNS by convention). If the table is in another schema, that's by design. If it *is* in CNS and still invisible, the future grant may postdate an older table — re-apply the RBAC stack to refresh the `on all tables` grants.

### Why does SVC get no CREATE privileges?

Deliberate: pipeline service accounts write *rows*, not *schema*. A compromised pipeline can corrupt data but can't drop or replace objects. Schema changes belong to Terraform (via git) or developers.

## Placeholder checklist (fresh fork)

Deploys will fail or misbehave until these are replaced with real values:

- [ ] `config/storage_integrations.csv` — `<your-azure-tenant-id>`
- [ ] `config/storage_integrations.csv` + `config/stages.csv` — the `snowopssa` storage account name
- [ ] `backend.tf` (root) + `terraform/rbac/backend.tf` — state storage account, if you named yours differently
- [ ] GitHub secrets + per-environment variables — see [CI/CD pipelines](cicd.md#one-time-github-setup)
- [ ] After first RBAC apply: `DESC INTEGRATION AZURE_BLOB_INTEGRATION` → grant the reported service principal access in Azure IAM
