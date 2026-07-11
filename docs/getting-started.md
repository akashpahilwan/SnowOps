# Getting Started

This guide takes you from a fresh clone to your first successful deployment. Expect it to take 30–45 minutes the first time.

## What you need before starting

| Requirement | Why |
|---|---|
| A Snowflake account | Where everything gets deployed. A [30-day trial](https://signup.snowflake.com/) works fine |
| An Azure subscription | Terraform remote state lives in Azure Blob Storage |
| A GitHub repository | CI/CD runs on GitHub Actions |
| Terraform ≥ 1.5 (local) | Only needed for local plan/apply — CI installs its own |
| Python ≥ 3.10 (local) | Runs `sync_config.py` and `deploy_tasks.py` locally |
| OpenSSL | Generates the JWT key pair |

---

## Step 1 — Generate a JWT key pair

This repo never uses passwords for Snowflake. Terraform and Python authenticate with an RSA key pair.

```bash
# Generate an encrypted private key (you'll be prompted for a passphrase — remember it)
openssl genrsa 2048 | openssl pkcs8 -topk8 -v2 aes256 -inform PEM -out rsa_key.p8

# Extract the public key
openssl rsa -in rsa_key.p8 -pubout -out rsa_key.pub
```

Keep `rsa_key.p8` somewhere safe. It must **never** be committed (the `.gitignore` blocks `*.p8`, but don't tempt fate).

## Step 2 — Create the deployment user in Snowflake

Log in to Snowflake as `ACCOUNTADMIN` and run:

```sql
USE ROLE USERADMIN;

CREATE USER TF_DEPLOYER
  DEFAULT_ROLE = SYSADMIN
  COMMENT = 'Terraform deployment service account';

USE ROLE SECURITYADMIN;
GRANT ROLE SYSADMIN TO USER TF_DEPLOYER;

-- Paste the contents of rsa_key.pub WITHOUT the BEGIN/END lines and without line breaks
ALTER USER TF_DEPLOYER SET RSA_PUBLIC_KEY = 'MIIBIjANBgkqh...';
```

Verify the key registration:

```sql
DESC USER TF_DEPLOYER;
-- RSA_PUBLIC_KEY_FP should show a SHA256 fingerprint
```

## Step 3 — Create the Azure state backend

Terraform state is stored remotely so CI runs and local runs share one source of truth.

```bash
az login

az group create --name snowops-tfstate-rg --location eastus2

az storage account create \
  --name snowopstfstate \
  --resource-group snowops-tfstate-rg \
  --sku Standard_LRS

az storage container create \
  --name tfstate \
  --account-name snowopstfstate
```

Grab the access key — you'll need it as a GitHub secret:

```bash
az storage account keys list --account-name snowopstfstate --query "[0].value" -o tsv
```

> If you use different names, update both `backend.tf` files (`backend.tf` at the root and `terraform/rbac/backend.tf`).

## Step 4 — Add GitHub secrets

In your repo: **Settings → Secrets and variables → Actions → New repository secret**

| Secret | Value |
|---|---|
| `SF_ACCOUNT_NAME` | Your Snowflake account name (the part after the org name) |
| `SF_USERNAME` | `TF_DEPLOYER` |
| `SF_PRIVATE_KEY` | The full contents of `rsa_key.p8`, including BEGIN/END lines |
| `SF_PRIVATE_KEY_PASSPHRASE` | The passphrase from Step 1 |
| `AZ_STA_ACCESS_KEY` | The storage account key from Step 3 |

> The Snowflake organization name is not a secret — it's hardcoded as `IVUTLPR` in `variables.tf` and the workflows. Change it there if yours differs.

## Step 5 — Review the placeholder values

A few files ship with placeholders that need your real values before the first apply:

- [ ] `config/storage_integrations.csv` — replace `<your-azure-tenant-id>` (find it with `az account show --query tenantId`)
- [ ] `config/storage_integrations.csv` and `config/stages.csv` — replace `snowopssa` with your actual storage account for data (this is separate from the tfstate account)
- [ ] `.github/workflows/objects.yml` — the `sf_account` outputs (`DEV_ACCOUNT_NAME` etc.) are placeholders; set your real account name(s)

After editing the CSVs, regenerate the JSON manifests:

```bash
python sync_config.py
```

## Step 6 — First deployment: RBAC

The RBAC stack must go first — it creates the databases, schemas, warehouses, and roles that everything else depends on.

**Via CI (recommended):** push to the `dev` branch. Any change under `config/` or `terraform/rbac/` triggers `.github/workflows/rbac.yml`.

**Locally:**

```bash
cd terraform/rbac
export ARM_ACCESS_KEY=<storage key from step 3>

terraform init
terraform plan \
  -var="SF_ACCOUNT_NAME=<account>" \
  -var="SF_USERNAME=TF_DEPLOYER" \
  -var="SF_PRIVATE_KEY=$(cat ~/rsa_key.p8)" \
  -var="SF_PRIVATE_KEY_PASSPHRASE=<passphrase>"
terraform apply  # same -var flags
```

After apply, verify in Snowflake:

```sql
SHOW DATABASES;        -- DEV_DB, QA_DB, PROD_DB
SHOW WAREHOUSES;       -- DEV_WH, QA_WH, PROD_WH
SHOW ROLES;            -- DEV_ADMIN, DEV_DEVELOPER, DEV_READER, DEV_SVC, ... MASTER_READER
```

## Step 7 — Second deployment: objects

With the infrastructure in place, deploy the tables, views, procedures, functions, and stages. Push any change under `resources/` to `dev`, or run locally from the repo root:

```bash
export ARM_ACCESS_KEY=<storage key>

terraform init
terraform apply \
  -var="SF_ACCOUNT_NAME=<account>" \
  -var="SF_USERNAME=TF_DEPLOYER" \
  -var="SF_PRIVATE_KEY=$(cat ~/rsa_key.p8)" \
  -var="SF_PRIVATE_KEY_PASSPHRASE=<passphrase>" \
  -var="SF_ROLE=SYSADMIN" \
  -var="SF_WAREHOUSE=DEV_WH" \
  -var="SF_ENV=DEV"

# Then deploy tasks
pip install -r requirements.txt
python deploy_tasks.py   # reads SF_* from environment or .env
```

Verify:

```sql
USE DATABASE DEV_DB;
SHOW TABLES IN SCHEMA RAW;      -- EMPLOYEES
SHOW TABLES IN SCHEMA EDW;      -- DIM_EMPLOYEES, FACT_PAYROLL
SHOW VIEWS IN SCHEMA CNS;       -- VW_EMPLOYEE_SUMMARY
SHOW TASKS IN SCHEMA CNS;       -- REFRESH_EMPLOYEE_SUMMARY
```

## You're done

From here on, the day-to-day workflow is:

1. Edit a CSV in `config/` (infrastructure) or a manifest + body file in `resources/` (objects)
2. Push to `dev`
3. CI syncs, plans, and applies
4. Promote by merging `dev → qa → main`

Next: read the [Architecture overview](architecture.md) to understand how the pieces fit, or jump straight to [Deploying objects](objects.md) / [RBAC guide](rbac.md) for the how-tos.
