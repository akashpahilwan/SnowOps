terraform {
  required_providers {
    snowflake = {
      source  = "Snowflake-Labs/snowflake"
      version = "~> 0.99"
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
  statement  = file("${path.cwd}/resources/views/view/${each.value["schema_path"]}")
  depends_on = [snowflake_table.table]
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
  statement  = file("${path.cwd}/resources/views/materialized/${each.value["schema_path"]}")
}

# ── Stored Procedures ─────────────────────────────────────────────────────────

resource "snowflake_procedure" "proc" {
  for_each        = local.procedures_map
  name            = each.value["name"]
  database        = each.value["database"]
  schema          = each.value["schema"]
  language        = each.value["language"]
  comment         = each.value["comment"]
  return_type     = each.value["return_type"]
  execute_as      = each.value["execute_as"]
  packages        = each.value["packages"]
  runtime_version = each.value["runtime_version"]
  handler         = each.value["handler"]
  statement       = file("${path.cwd}/resources/procedures/${each.value["schema_path"]}")

  dynamic "arguments" {
    for_each = lookup(each.value, "arguments", [])
    content {
      name = arguments.value["name"]
      type = arguments.value["type"]
    }
  }
}

# ── Functions ─────────────────────────────────────────────────────────────────

resource "snowflake_function" "function" {
  for_each        = local.p_function_map
  name            = each.value["name"]
  database        = each.value["database"]
  schema          = each.value["schema"]
  comment         = each.value["comment"]
  return_type     = each.value["return_type"]
  language        = each.value["language"]
  runtime_version = each.value["runtime_version"]
  handler         = each.value["handler"]
  packages        = each.value["packages"]
  statement       = file("${path.cwd}/resources/functions/${each.value["schema_path"]}")

  dynamic "arguments" {
    for_each = lookup(each.value, "arguments", [])
    content {
      name = arguments.value["name"]
      type = arguments.value["type"]
    }
  }
}
