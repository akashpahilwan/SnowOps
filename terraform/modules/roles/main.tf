locals { env = upper(var.environment) }

resource "snowflake_role" "admin"           { name = "${local.env}_ADMIN";     comment = "Admin for ${local.env}" }
resource "snowflake_role" "developer"       { name = "${local.env}_DEVELOPER"; comment = "Developer for ${local.env}" }
resource "snowflake_role" "reader"          { name = "${local.env}_READER";    comment = "Reader for ${local.env}" }
resource "snowflake_role" "service_account" { name = "${local.env}_SVC";       comment = "Pipeline service account for ${local.env}" }

resource "snowflake_role_grants" "admin_gets_developer"    { role_name = snowflake_role.developer.name;       roles = [snowflake_role.admin.name] }
resource "snowflake_role_grants" "developer_gets_reader"   { role_name = snowflake_role.reader.name;          roles = [snowflake_role.developer.name] }

resource "snowflake_database_grant" "developer_usage" { database_name = var.database_name; privilege = "USAGE";      roles = [snowflake_role.developer.name, snowflake_role.service_account.name] }
resource "snowflake_database_grant" "reader_usage"    { database_name = var.database_name; privilege = "USAGE";      roles = [snowflake_role.reader.name] }

resource "snowflake_schema_grant" "developer_schemas" {
  for_each      = toset(["RAW", "STAGING", "ITG", "EDW", "CNS"])
  database_name = var.database_name
  schema_name   = each.value
  privilege     = "USAGE"
  roles         = [snowflake_role.developer.name, snowflake_role.service_account.name]
}

# Readers only access the consumption layer
resource "snowflake_schema_grant" "reader_cns" {
  database_name = var.database_name
  schema_name   = "CNS"
  privilege     = "USAGE"
  roles         = [snowflake_role.reader.name]
}

resource "snowflake_table_grant" "developer_all" {
  for_each      = toset(["RAW", "STAGING", "ITG", "EDW", "CNS"])
  database_name = var.database_name
  schema_name   = each.value
  privilege     = "ALL PRIVILEGES"
  roles         = [snowflake_role.developer.name, snowflake_role.service_account.name]
  on_future     = true
}

# Readers get SELECT on CNS (consumption/presentation layer only)
resource "snowflake_table_grant" "reader_select_cns" {
  database_name = var.database_name
  schema_name   = "CNS"
  privilege     = "SELECT"
  roles         = [snowflake_role.reader.name]
  on_future     = true
}

resource "snowflake_warehouse_grant" "developer_usage" { warehouse_name = var.warehouse_name; privilege = "USAGE"; roles = [snowflake_role.developer.name, snowflake_role.service_account.name] }
resource "snowflake_warehouse_grant" "reader_usage"    { warehouse_name = var.warehouse_name; privilege = "USAGE"; roles = [snowflake_role.reader.name] }
