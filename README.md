# SnowOps

**A complete Snowflake platform as code.** Databases, warehouses, RBAC roles, user assignments, integrations, tables, views, procedures, functions, stages, and tasks — all defined in version-controlled config files and deployed automatically by GitHub Actions.

The core idea: **humans edit CSVs and manifests; pipelines do everything else.**

```
config/*.csv ──► sync_config.py ──► JSON manifests ──► Terraform ──► Snowflake
  (edit)          (CI runs it)      (git = audit log)   (CI runs it)
```

## Highlights

- **Manifest-driven everything** — adding a database, role, user grant, or table is a one-row/one-entry change. No hand-written SQL grants, no ClickOps.
- **`is_active` lifecycle gate** — flip to `false` and the resource is dropped/revoked on the next deploy, with the git commit as the audit record.
- **Three environments, one pattern** — DEV / QA / PROD map to the `dev` / `qa` / `main` branches; promotion is a merge.
- **Real RBAC design** — grant templates (ADMIN / DEVELOPER / SVC / READER), role hierarchy, future-ownership so developers can DROP what they create while IaC-managed objects stay protected, and a cross-environment MASTER_READER.
- **Layered schemas** — RAW → STAGING → ITG → EDW → CNS in every database, with working example objects for every type at every layer.
- **Keyless auth** — JWT key-pair everywhere; no passwords in code, CI, or state.
- **12-factor CI** — all config enters through GitHub secrets and per-environment variables (`TF_VAR_*` for Terraform, `SF_*` for Python); zero hardcoded values in workflows.

## Documentation

| Guide | What's in it |
|---|---|
| [**Getting started**](docs/getting-started.md) | Zero to first deploy: key pair, Snowflake user, Azure state backend, GitHub setup, first apply |
| [**Architecture**](docs/architecture.md) | The two-stack design, schema layers, environments, `is_active`, repo map |
| [**RBAC guide**](docs/rbac.md) | Grant templates, why ownership enables DROP, integrations, user on/offboarding |
| [**Deploying objects**](docs/objects.md) | Worked examples: tables, views, materialized views, procedures, UDFs, stages, tasks |
| [**CI/CD pipelines**](docs/cicd.md) | Both workflows step by step, GitHub environments/secrets/vars setup, local runs |
| [**Config reference**](docs/config-reference.md) | Every column of every config CSV |
| [**Troubleshooting**](docs/troubleshooting.md) | Common errors, FAQs, fresh-fork placeholder checklist |

## Quick tour

```
SnowOps/
├── config/                  ← infrastructure source of truth (CSV): DBs, WHs, roles,
│                              users↔roles, storage integrations, network rules, EAIs
├── resources/
│   ├── infrastructure/      ← generated JSON manifests (don't edit by hand)
│   ├── tables.json + tables/          ← object manifests + body files
│   ├── views.json  + views/
│   ├── procedures.json + procedures/
│   ├── functions.json  + functions/
│   ├── stages.json
│   └── tasks.json + tasks/
├── terraform/rbac/          ← RBAC stack: all 3 environments, one state
├── main.tf …                ← objects stack: one environment per run (branch decides)
├── sync_config.py           ← CSV/Excel → JSON
├── deploy_tasks.py          ← Snowflake tasks (SUSPEND → DROP → CREATE → RESUME)
└── .github/workflows/       ← rbac.yml + objects.yml
```

## Everyday operations

| I want to… | Edit | Deployed by |
|---|---|---|
| Add a database / warehouse | `config/databases.csv` / `warehouses.csv` | `rbac.yml` |
| Add a role or change its privileges | `config/roles.csv` | `rbac.yml` |
| Onboard / offboard a user | `config/user_roles.csv` | `rbac.yml` |
| Connect cloud storage or an external API | `config/storage_integrations.csv` / `network_rules.csv` / `external_access_integrations.csv` | `rbac.yml` |
| Add a table / view / procedure / UDF / stage | `resources/<type>.json` + a body file | `objects.yml` |
| Add or schedule a task | `resources/tasks.json` + a body file | `objects.yml` |
| Delete anything | set its `is_active` to `false` | either |

Then: **push to `dev` → verify → merge to `qa` → merge to `main`.**

## Stack

Snowflake · Terraform (`snowflakedb/snowflake` provider v2.18) · GitHub Actions · Python 3.11 · Azure Blob Storage (remote state)
