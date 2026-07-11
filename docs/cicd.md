# CI/CD Pipelines

Two GitHub Actions workflows deploy everything. Neither contains hardcoded credentials or per-environment values — all configuration flows in through GitHub **secrets** and **environment variables**.

## How configuration reaches the tools

Both Terraform and the Python scripts are configured purely through environment variables, set once at the job level:

```
GitHub Secrets ─────────┐
                        ├──►  job-level env: block  ──┬──►  TF_VAR_SF_USERNAME ──► Terraform var.SF_USERNAME
GitHub Environment vars ┘                             └──►  SF_USERNAME ──────────► deploy_tasks.py os.environ
```

- **Terraform** automatically maps any `TF_VAR_<name>` environment variable to `var.<name>` — no `-var` flags anywhere.
- **`deploy_tasks.py`** reads the plain `SF_*` names from `os.environ`.
- Both sets point at the same secrets/vars, so a value is defined exactly once per environment.

The same works locally: export `TF_VAR_*` / `SF_*` in your shell (or use a `.env` file for Python — see `.env.example`) and run the identical commands CI runs.

## One-time GitHub setup

### 1. Create three environments

**Settings → Environments** → create `dev`, `qa`, and `prod`.

On `prod`, consider adding a **required reviewer** — every push to `main` will then pause for approval before touching production.

### 2. Repository-level secrets (shared by all environments)

**Settings → Secrets and variables → Actions → Secrets:**

| Secret | Value |
|---|---|
| `SF_ACCOUNT_NAME` | Snowflake account name |
| `SF_USERNAME` | `TF_DEPLOYER` |
| `SF_PRIVATE_KEY` | Full contents of `rsa_key.p8` |
| `SF_PRIVATE_KEY_PASSPHRASE` | Key passphrase |
| `AZ_STA_ACCESS_KEY` | Azure storage account key (Terraform state) |

> If your environments live in *different Snowflake accounts*, define `SF_ACCOUNT_NAME` as an environment-level secret in each environment instead of a repository secret.

### 3. Per-environment variables (non-secret config)

**Settings → Secrets and variables → Actions → Variables**, defined inside each environment:

| Variable | `dev` | `qa` | `prod` |
|---|---|---|---|
| `SF_ENV` | `DEV` | `QA` | `PROD` |
| `SF_ROLE` | `DEV_SVC` | `QA_SVC` | `PROD_SVC` |
| `SF_WAREHOUSE` | `DEV_WH` | `QA_WH` | `PROD_WH` |

The workflow's `environment:` key maps the branch to the GitHub environment (`dev` → dev, `qa` → qa, `main` → prod), and `${{ vars.SF_ENV }}` etc. resolve to that environment's values automatically. Adding a fourth environment means creating one more GitHub environment with three variables — no workflow edits.

## Workflow 1: `rbac.yml` — infrastructure

**Triggers on** pushes to `dev` / `qa` / `main` touching `config/**`, `resources/infrastructure/**`, or `terraform/rbac/**`.

```
1. python sync_config.py            CSV → JSON manifests
2. commit manifests back            keeps generated JSON in git (audit trail)
3. terraform init / plan / apply    in terraform/rbac/, as SYSADMIN
```

Deploys: databases, schemas, warehouses, roles, all grants, user-role assignments, storage integrations, network rules, external access integrations, MASTER_READER.

Note: the RBAC stack manages **all three environments in a single apply** (one state file). The `environment:` mapping on this job exists for approval gates and audit context, not for scoping what gets deployed.

## Workflow 2: `objects.yml` — data objects

**Triggers on** pushes to `dev` / `qa` / `main` touching `resources/**`, `main.tf`, `local.tf`, or `variables.tf`.

```
1. terraform init / plan / apply    repo root — tables, views, procs, functions, stages
2. pip install + python deploy_tasks.py    tasks: SUSPEND → DROP → CREATE → RESUME
```

Unlike RBAC, this stack deploys **one environment per run** — the branch decides which, via the per-environment `SF_ENV` / `SF_ROLE` / `SF_WAREHOUSE` variables.

## Promotion flow

```
feature work ──► push dev ──► auto-deploy DEV
                    │
                    ▼ merge dev → qa
               auto-deploy QA
                    │
                    ▼ merge qa → main   (+ reviewer approval if configured)
               auto-deploy PROD
```

The manifests don't change between environments — the same JSON that deployed to DEV deploys to PROD when the merge lands.

## Running everything locally

```bash
# Shared setup
export ARM_ACCESS_KEY=<azure storage key>
export TF_VAR_SF_ACCOUNT_NAME=<account>
export TF_VAR_SF_USERNAME=TF_DEPLOYER
export TF_VAR_SF_PRIVATE_KEY="$(cat ~/rsa_key.p8)"
export TF_VAR_SF_PRIVATE_KEY_PASSPHRASE=<passphrase>

# RBAC stack
python sync_config.py
cd terraform/rbac && terraform init && terraform plan

# Objects stack (from repo root; pick the environment yourself)
# Deploy as the environment's DEVELOPER role so it OWNS the objects (ownership = DROP rights).
export TF_VAR_SF_ENV=DEV TF_VAR_SF_ROLE=DEV_DEVELOPER TF_VAR_SF_WAREHOUSE=DEV_WH
terraform init && terraform plan

# Tasks (Python reads the plain SF_* names — or a .env file via python-dotenv)
export SF_ORGANIZATION_NAME=IVUTLPR SF_ACCOUNT_NAME=<account> \
       SF_USERNAME=TF_DEPLOYER SF_PRIVATE_KEY="$(cat ~/rsa_key.p8)" \
       SF_PRIVATE_KEY_PASSPHRASE=<passphrase> SF_ROLE=DEV_DEVELOPER \
       SF_WAREHOUSE=DEV_WH SF_ENV=DEV
# Tasks deploy as DEV_DEVELOPER (owns + resumes them). SVC can't: no CREATE/EXECUTE TASK by design.
python deploy_tasks.py
```

## Concurrency caveat

The `rbac.yml` commit-back step pushes a commit from CI. That commit touches `resources/infrastructure/`, which is itself a trigger path — but GitHub Actions does not trigger workflows from pushes made with the default `GITHUB_TOKEN`, so there is no infinite loop.
