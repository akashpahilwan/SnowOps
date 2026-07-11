output "databases" {
  value = { for k, v in snowflake_database.db : k => v.name }
}

output "warehouses" {
  value = { for k, v in snowflake_warehouse.wh : k => v.name }
}

output "roles" {
  value = { for k, v in snowflake_account_role.role : k => v.name }
}

output "master_reader_role" {
  value = snowflake_account_role.master_reader.name
}
