# SQL bootstrap — manual create steps

Run-once SQL that must be executed **by hand** (Snowsight worksheet or `snow sql -f`)
before the Terraform stacks can run. Everything here is the small set of objects
Terraform **cannot** manage for itself.

## Why this folder exists

The RBAC Terraform stack (`terraform/rbac/`) **assigns roles to users** but does
**not create the users** — see the comment in `terraform/rbac/main.tf`:

> Snowflake users must already exist — Terraform assigns roles, not creates users.

`config/user_roles.csv` references four users, and nothing in the repo creates them.
This folder closes that gap, plus the auth bootstrap for the deployer service account.

Chicken-and-egg: Terraform authenticates as `TF_DEPLOYER` using role `SYSADMIN`, so
that user + key + role grant must exist **before** the very first `terraform apply`.

## What is NOT here

Databases, schemas, warehouses, account roles, and every grant are created by the
**RBAC Terraform stack** (`config/*.csv` → `sync_config.py` → `resources/infrastructure/*.json`
→ `terraform/rbac/`). Do **not** duplicate that DDL here.

## Prerequisites

1. An RSA key pair per service account — see `docs/getting-started.md` Step 1:
   ```bash
   openssl genrsa 2048 | openssl pkcs8 -topk8 -v2 aes256 -inform PEM -out rsa_key.p8
   openssl rsa -in rsa_key.p8 -pubout -out rsa_key.pub
   ```
   For `RSA_PUBLIC_KEY = '...'` paste the body of `rsa_key.pub` **without** the
   `-----BEGIN/END PUBLIC KEY-----` lines and without line breaks.
2. `ACCOUNTADMIN` access to the Snowflake account (`IVUTLPR`).

## Run order

| # | File | Run as | Creates |
|---|------|--------|---------|
| 00 | `00_create_deployer_user.sql` | `ACCOUNTADMIN` | `TF_DEPLOYER` + `GRANT SYSADMIN` + RSA key (the Terraform auth bootstrap) |
| 01 | `01_create_users.sql` | `USERADMIN` | `AKASH_PAHILWAN`, `PIPELINE_SVC`, `ANALYST_USER` (role grants handled later by Terraform) |

Then run the RBAC stack (`docs/getting-started.md` Step 6). Because Snowflake resolves
`DEFAULT_ROLE` / `DEFAULT_WAREHOUSE` lazily at login, it is fine that those roles and
warehouses don't exist yet when these scripts run.

## Users created

| Username | Type | Auth | Role grants (by Terraform via `user_roles.csv`) |
|----------|------|------|--------------------------------------------------|
| `TF_DEPLOYER`    | service | RSA key | `SYSADMIN` — granted manually in step 00 only (not via Terraform) |
| `AKASH_PAHILWAN` | person  | RSA key (or password) | `DEV_DEVELOPER`, `QA_DEVELOPER`, `PROD_READER` |
| `PIPELINE_SVC`   | service | RSA key | `DEV_SVC`, `QA_SVC`, `PROD_SVC` |
| `ANALYST_USER`   | person  | RSA key (or password) | `DEV_READER`, `MASTER_READER` |

> Note: `TF_DEPLOYER`'s `SYSADMIN` grant is intentionally **not** in `user_roles.csv`.
> It must exist before the first Terraform run, so step 00 grants it manually and
> Terraform does not manage it.

## Verify

```sql
SHOW USERS;
DESC USER TF_DEPLOYER;   -- RSA_PUBLIC_KEY_FP should show a SHA256 fingerprint
SHOW GRANTS TO USER TF_DEPLOYER;
```
