# Deploying Objects

How to add, change, and remove tables, views, procedures, functions, stages, and tasks. Every type follows the same two-file pattern, and the repo ships a working example of each.

## The manifest + body pattern

Every object needs exactly two edits:

1. **Register it** in the type's index manifest (`resources/tables.json`, `views.json`, …) — this holds the *metadata*: where it lives, whether it's active.
2. **Define it** in a body file under the type's folder — this holds the *content*: columns, SQL, or Python.

File naming is always `<database>__<schema>__<object_name>` — lowercase, double underscores:

```
dev_db__raw__employees.json        →  DEV_DB.RAW.EMPLOYEES
dev_db__cns__vw_employee_summary.sql  →  DEV_DB.CNS.VW_EMPLOYEE_SUMMARY
```

Push the two files to `dev` and `.github/workflows/objects.yml` plans and applies. Promote by merging to `qa`, then `main`.

## Removing or renaming

- **Remove:** set `is_active: false` in the manifest. Terraform drops the object on the next apply. Don't delete the entry until after that apply has run.
- **Rename:** Terraform sees a rename as drop-old + create-new. Data in a renamed *table* is lost — copy it first if it matters.

---

## Tables

**Manifest** — `resources/tables.json`:

```json
"dev_db__raw__employees": {
  "database": "DEV_DB",
  "schema": "RAW",
  "name": "EMPLOYEES",
  "schema_path": "dev_db__raw__employees.json",
  "comment": "Raw employee data loaded from source",
  "change_tracking": false,
  "is_active": true
}
```

**Body** — `resources/tables/dev_db__raw__employees.json`:

```json
{
  "table_config": {
    "primary_key": ["EMPID"]
  },
  "columns": [
    { "name": "EMPID",  "type": "VARCHAR(50)", "nullable": false, "comment": "Employee id" },
    { "name": "SALARY", "type": "NUMBER(12,2)", "nullable": true },
    {
      "name": "LOAD_DATE",
      "type": "DATE",
      "nullable": false,
      "default": { "expression": "CURRENT_DATE()" }
    }
  ]
}
```

Notes:
- `default` accepts `expression` (e.g. `CURRENT_TIMESTAMP()`) or `constant` (a literal).
- `table_config.primary_key` is optional; when present, Terraform adds an (unenforced) PK constraint.
- Every table automatically gets a `_SNOWFLAKE_ENV` column stamped with DEV/QA/PROD — don't declare it yourself.
- Repo examples: `dev_db__raw__employees`, `dev_db__staging__employees`, `dev_db__itg__employees`, `dev_db__edw__dim_employees`, `dev_db__edw__fact_payroll`.

## Views

**Manifest** — the `"views"` block of `resources/views.json`:

```json
"dev_db__cns__vw_employee_summary": {
  "database": "DEV_DB",
  "schema": "CNS",
  "name": "VW_EMPLOYEE_SUMMARY",
  "schema_path": "dev_db__cns__vw_employee_summary.sql",
  "is_secure": false,
  "is_active": true
}
```

**Body** — `resources/views/view/dev_db__cns__vw_employee_summary.sql` — just the SELECT (no `CREATE VIEW` wrapper):

```sql
SELECT
    DEPARTMENT,
    COUNT(EMPID)  AS HEADCOUNT,
    AVG(SALARY)   AS AVG_SALARY
FROM DEV_DB.EDW.DIM_EMPLOYEES
GROUP BY DEPARTMENT
```

Always fully-qualify referenced objects (`DB.SCHEMA.NAME`). Set `is_secure: true` for views crossing trust boundaries.

## Materialized views

Same as views but in the `"m_views"` block of `views.json`, with body files under `resources/views/materialized/`. Extra manifest fields: `comment`, `or_replace`. They're refreshed by Snowflake automatically and billed against the deploy warehouse — keep them for genuinely hot aggregations. Repo example: `dev_db__edw__mv_dept_headcount`.

## Stored procedures (SQL)

**Manifest** — `resources/procedures.json`:

```json
"dev_db__staging__transform_employees": {
  "database": "DEV_DB",
  "schema": "STAGING",
  "name": "TRANSFORM_EMPLOYEES",
  "language": "SQL",
  "return_type": "VARCHAR",
  "execute_as": "CALLER",
  "comment": "Cleanse and merge RAW employees into STAGING",
  "schema_path": "dev_db__staging__transform_employees.sql",
  "arguments": [ { "name": "run_date", "type": "DATE" } ],
  "is_active": true
}
```

**Body** — `resources/procedures/dev_db__staging__transform_employees.sql` — the `DECLARE…BEGIN…END` block only (no `CREATE PROCEDURE` wrapper). Reference arguments with `:arg_name`:

```sql
DECLARE
    v_rows INTEGER := 0;
BEGIN
    MERGE INTO DEV_DB.STAGING.EMPLOYEES tgt
    USING (SELECT * FROM DEV_DB.RAW.EMPLOYEES WHERE DATE(UPDATED_AT) = :run_date) src
    ON tgt.EMPID = src.EMPID
    WHEN MATCHED THEN UPDATE SET ...
    WHEN NOT MATCHED THEN INSERT ...;
    v_rows := SQLROWCOUNT;
    RETURN 'Transformed ' || v_rows || ' rows';
END;
```

Python procedures work the same way with `"language": "PYTHON"` plus `runtime_version`, `packages`, and `handler` fields.

## Functions (UDFs)

**Manifest** — the `"p_functions"` block of `resources/functions.json`:

```json
"dev_db__itg__udf_get_salary_band": {
  "database": "DEV_DB",
  "schema": "ITG",
  "name": "UDF_GET_SALARY_BAND",
  "language": "PYTHON",
  "return_type": "VARCHAR",
  "runtime_version": "3.11",
  "handler": "udf_get_salary_band",
  "packages": ["snowflake-snowpark-python"],
  "schema_path": "dev_db__itg__udf_get_salary_band.py",
  "arguments": [ { "name": "salary", "type": "FLOAT" } ],
  "is_active": true
}
```

**Body** — `resources/functions/dev_db__itg__udf_get_salary_band.py`:

```python
def udf_get_salary_band(salary: float) -> str:
    if salary is None:
        return "UNKNOWN"
    if salary < 60_000:
        return "L1"
    ...
```

> `handler` must exactly match the function name defined in the `.py` file — a mismatch deploys fine but fails at query time.

SQL UDFs use `"language": "SQL"` and a `.sql` body containing just the expression.

## Stages

**Manifest** — `resources/stages.json`. Two kinds:

```json
"dev_db__raw__azure_stage": {
  "name": "AZURE_RAW_STAGE",
  "database": "DEV_DB",
  "schema": "RAW",
  "stage_type": "EXTERNAL",
  "url": "azure://<account>.blob.core.windows.net/raw/",
  "storage_integration": "AZURE_BLOB_INTEGRATION",
  "is_active": true
},
"dev_db__raw__internal_stage": {
  "name": "INTERNAL_RAW_STAGE",
  "database": "DEV_DB",
  "schema": "RAW",
  "stage_type": "INTERNAL",
  "url": "",
  "storage_integration": "",
  "is_active": true
}
```

No body file — the manifest is the whole definition. External stages need a storage integration that already exists (created by the RBAC stack — see the [RBAC guide](rbac.md#storage-integrations--configstorage_integrationscsv)).

## Tasks

Tasks are the one type **not** deployed by Terraform — `deploy_tasks.py` handles them, because tasks need a SUSPEND → DROP → CREATE → RESUME cycle on every change.

**Manifest** — `resources/tasks.json`:

```json
"dev_db__cns__refresh_employee_summary": {
  "database": "DEV_DB",
  "schema": "CNS",
  "name": "REFRESH_EMPLOYEE_SUMMARY",
  "version": 1,
  "schedule": "USING CRON 0 6 * * 1-5 America/New_York",
  "warehouse": "DEV_WH",
  "path": "dev_db__cns__refresh_employee_summary.sql",
  "suspend_dev": false,
  "suspend_qa": false,
  "suspend_prod": false,
  "is_active": true
}
```

**Body** — `resources/tasks/dev_db__cns__refresh_employee_summary.sql` — the statement the task runs:

```sql
CALL DEV_DB.RAW.LOAD_EMPLOYEES(CURRENT_DATE() - 1);
```

Task-specific behavior:
- **Chaining:** give a task a `predecessors` list instead of `schedule` and it's created with `AFTER <predecessor>`. The deployer topologically sorts, so parents always deploy first.
- **Per-env suspension:** `suspend_dev` / `suspend_qa` / `suspend_prod` control whether the task is left RESUMED or SUSPENDED after deployment in each environment — e.g. run a task in PROD only by setting `suspend_dev: true, suspend_qa: true, suspend_prod: false`.
- Omitting `warehouse` makes it a serverless task.

## Checklist for any new object

- [ ] Manifest entry added, keyed `<db>__<schema>__<name>`
- [ ] Body file created with the identical stem (except stages — manifest only)
- [ ] `schema_path` / `path` matches the body filename exactly
- [ ] Referenced objects are fully qualified and exist (or deploy in the same run)
- [ ] Schema is one of RAW / STAGING / ITG / EDW / CNS
- [ ] `is_active: true`
- [ ] Pushed to `dev` first, promoted via `qa` → `main`
