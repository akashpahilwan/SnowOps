output "admin_role"           { value = snowflake_role.admin.name }
output "developer_role"       { value = snowflake_role.developer.name }
output "reader_role"          { value = snowflake_role.reader.name }
output "service_account_role" { value = snowflake_role.service_account.name }
