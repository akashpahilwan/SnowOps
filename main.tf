terraform {
  required_providers {
    snowflake = {
      source  = "snowflakedb/snowflake"
      version = "~> 2.18"
    }
  }
}

provider "snowflake" {
  organization_name      = var.SF_ORGANIZATION_NAME
  account_name           = var.SF_ACCOUNT_NAME
  user                   = var.SF_USERNAME
  authenticator          = "SNOWFLAKE_JWT"
  private_key            = var.SF_PRIVATE_KEY
  private_key_passphrase = var.SF_PRIVATE_KEY_PASSPHRASE
  role                   = var.SF_ROLE
  warehouse              = var.SF_WAREHOUSE

  # Several v2 resources are still gated behind preview flags in ~> 2.18.
  preview_features_enabled = [
    "snowflake_table_resource",
    "snowflake_table_constraint_resource",
    "snowflake_materialized_view_resource",
    "snowflake_procedure_sql_resource",
    "snowflake_procedure_python_resource",
    "snowflake_function_python_resource",
    "snowflake_function_sql_resource",
    "snowflake_stage_resource",
  ]
}

# ── Tables ────────────────────────────────────────────────────────────────────

resource "snowflake_table" "table" {
  for_each        = local.table_map
  database        = each.value["database"]
  schema          = each.value["schema"]
  name            = each.value["name"]
  comment         = each.value["comment"]
  change_tracking = each.value["change_tracking"]
  cluster_by      = contains(keys(each.value), "cluster_by") ? each.value["cluster_by"] : null

  dynamic "column" {
    for_each = jsondecode(file("${path.cwd}/resources/tables/${each.value["schema_path"]}")).columns
    content {
      name     = column.value["name"]
      type     = column.value["type"]
      nullable = lookup(column.value, "nullable", true)
      comment  = lookup(column.value, "comment", null)

      dynamic "default" {
        for_each = contains(keys(column.value), "default") ? [column.value.default] : []
        content {
          expression = lookup(default.value, "expression", null)
          constant   = lookup(default.value, "constant", null)
        }
      }
    }
  }

  column {
    name = "_SNOWFLAKE_ENV"
    type = "VARCHAR(10)"
    default {
      constant = var.SF_ENV
    }
  }
}

resource "snowflake_table_constraint" "primary_key" {
  for_each = {
    for k, v in local.table_map :
    k => v if contains(keys(jsondecode(file("${path.cwd}/resources/tables/${v["schema_path"]}")).table_config), "primary_key")
  }
  name       = "${each.value.name}_pk"
  table_id   = "${each.value.database}.${each.value.schema}.${each.value.name}"
  type       = "PRIMARY KEY"
  columns    = jsondecode(file("${path.cwd}/resources/tables/${each.value["schema_path"]}")).table_config.primary_key
  depends_on = [snowflake_table.table]
  enable     = false
  deferrable = false
}

# ── Views ─────────────────────────────────────────────────────────────────────

resource "snowflake_view" "view" {
  for_each   = local.view_map
  database   = each.value["database"]
  schema     = each.value["schema"]
  name       = each.value["name"]
  is_secure  = each.value["is_secure"]
  statement  = replace(file("${path.cwd}/resources/views/view/${each.value["schema_path"]}"), "DEV_DB", local.env_db)
  # Views may reference UDFs (e.g. VW_ACTIVE_EMPLOYEES uses UDF_MASK_EMAIL),
  # so they must be created after functions as well as tables.
  depends_on = [snowflake_table.table, snowflake_function_python.function, snowflake_function_sql.function]
}

resource "snowflake_materialized_view" "view" {
  for_each   = local.m_view_map
  database   = each.value["database"]
  schema     = each.value["schema"]
  name       = each.value["name"]
  warehouse  = var.SF_WAREHOUSE
  comment    = each.value["comment"]
  or_replace = each.value["or_replace"]
  is_secure  = each.value["is_secure"]
  statement  = replace(file("${path.cwd}/resources/views/materialized/${each.value["schema_path"]}"), "DEV_DB", local.env_db)
  depends_on = [snowflake_table.table]
}

# ── Stored Procedures (SQL) ───────────────────────────────────────────────────

resource "snowflake_procedure_sql" "proc" {
  for_each             = { for k, v in local.procedures_map : k => v if v["language"] == "SQL" }
  database             = each.value["database"]
  schema               = each.value["schema"]
  name                 = each.value["name"]
  comment              = each.value["comment"]
  return_type          = each.value["return_type"]
  execute_as           = each.value["execute_as"]
  procedure_definition = replace(file("${path.cwd}/resources/procedures/${each.value["schema_path"]}"), "DEV_DB", local.env_db)

  dynamic "arguments" {
    for_each = lookup(each.value, "arguments", [])
    content {
      arg_name      = arguments.value["name"]
      arg_data_type = arguments.value["type"]
    }
  }
}

# ── Stored Procedures (Python) ────────────────────────────────────────────────

resource "snowflake_procedure_python" "proc" {
  for_each             = { for k, v in local.procedures_map : k => v if v["language"] == "PYTHON" }
  database             = each.value["database"]
  schema               = each.value["schema"]
  name                 = each.value["name"]
  comment              = each.value["comment"]
  return_type          = each.value["return_type"]
  execute_as           = each.value["execute_as"]
  runtime_version      = each.value["runtime_version"]
  snowpark_package     = lookup(each.value, "snowpark_package", "1.9.0")
  packages             = each.value["packages"]
  handler              = each.value["handler"]
  procedure_definition = replace(file("${path.cwd}/resources/procedures/${each.value["schema_path"]}"), "DEV_DB", local.env_db)

  dynamic "arguments" {
    for_each = lookup(each.value, "arguments", [])
    content {
      arg_name      = arguments.value["name"]
      arg_data_type = arguments.value["type"]
    }
  }
}

# ── Functions (Python UDFs/UDTFs) ─────────────────────────────────────────────

resource "snowflake_function_python" "function" {
  for_each            = { for k, v in local.p_function_map : k => v if v["language"] == "PYTHON" }
  database            = each.value["database"]
  schema              = each.value["schema"]
  name                = each.value["name"]
  comment             = each.value["comment"]
  return_type         = each.value["return_type"]
  runtime_version     = each.value["runtime_version"]
  handler             = each.value["handler"]
  packages            = each.value["packages"]
  function_definition = replace(file("${path.cwd}/resources/functions/${each.value["schema_path"]}"), "DEV_DB", local.env_db)

  dynamic "arguments" {
    for_each = lookup(each.value, "arguments", [])
    content {
      arg_name      = arguments.value["name"]
      arg_data_type = arguments.value["type"]
    }
  }
}

# ── Stages ───────────────────────────────────────────────────────────────────

resource "snowflake_stage" "external_stage" {
  for_each            = { for k, v in local.stage_map : k => v if v["stage_type"] == "EXTERNAL" }
  database            = each.value["database"]
  schema              = each.value["schema"]
  name                = each.value["name"]
  url                 = each.value["url"]
  storage_integration = each.value["storage_integration"]
  comment             = each.value["comment"]
}

resource "snowflake_stage" "internal_stage" {
  for_each = { for k, v in local.stage_map : k => v if v["stage_type"] == "INTERNAL" }
  database = each.value["database"]
  schema   = each.value["schema"]
  name     = each.value["name"]
  comment  = each.value["comment"]
}

# ── Functions (SQL UDFs) ──────────────────────────────────────────────────────

resource "snowflake_function_sql" "function" {
  for_each            = { for k, v in local.p_function_map : k => v if v["language"] == "SQL" }
  database            = each.value["database"]
  schema              = each.value["schema"]
  name                = each.value["name"]
  comment             = each.value["comment"]
  return_type         = each.value["return_type"]
  function_definition = replace(file("${path.cwd}/resources/functions/${each.value["schema_path"]}"), "DEV_DB", local.env_db)

  dynamic "arguments" {
    for_each = lookup(each.value, "arguments", [])
    content {
      arg_name      = arguments.value["name"]
      arg_data_type = arguments.value["type"]
    }
  }
}
