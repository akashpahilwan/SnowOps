locals {
  # ── Load manifests ─────────────────────────────────────────────────────────

  databases  = jsondecode(file("${path.module}/../../resources/infrastructure/databases.json"))["databases"]
  db_map     = { for k, v in local.databases : k => v if try(v["is_active"], false) == true }

  warehouses = jsondecode(file("${path.module}/../../resources/infrastructure/warehouses.json"))["warehouses"]
  wh_map     = { for k, v in local.warehouses : k => v if try(v["is_active"], false) == true }

  roles    = jsondecode(file("${path.module}/../../resources/infrastructure/roles.json"))["roles"]
  role_map = { for k, v in local.roles : k => v if try(v["is_active"], false) == true }

  user_roles    = jsondecode(file("${path.module}/../../resources/infrastructure/user_roles.json"))["user_roles"]
  user_role_map = { for k, v in local.user_roles : k => v if try(v["is_active"], false) == true }

  storage_integrations    = jsondecode(file("${path.module}/../../resources/infrastructure/storage_integrations.json"))["storage_integrations"]
  storage_integration_map = { for k, v in local.storage_integrations : k => v if try(v["is_active"], false) == true }

  network_rules    = jsondecode(file("${path.module}/../../resources/infrastructure/network_rules.json"))["network_rules"]
  network_rule_map = { for k, v in local.network_rules : k => v if try(v["is_active"], false) == true }

  # external_access_integrations: deployed by deploy_external_access.py, not Terraform
  # (the ~> 2.18 provider has no external-access-integration resource).

  # ── Flatten: one (database, schema) pair per schema in each database ───────

  db_schema_flat = flatten([
    for db_key, db in local.db_map : [
      for schema in try(db.schemas, []) : {
        key      = "${db_key}__${lower(schema)}"
        database = db.name
        schema   = schema
      }
    ]
  ])
  db_schema_map = { for entry in local.db_schema_flat : entry.key => entry }

  # ── Flatten: one (role, parent_role) pair per inheritance entry ────────────

  # inherits_from = [P] means this role should gain P's privileges. In Snowflake that is
  # GRANT ROLE P TO ROLE <role>, i.e. <role> (parent) inherits P (child). So:
  #   inherited_role = P        (the role being granted — Snowflake "child")
  #   holder_role    = role.name (the role that inherits it — Snowflake "parent")
  role_inheritance_flat = flatten([
    for role_key, role in local.role_map : [
      for parent in try(role.inherits_from, []) : {
        key            = "${role_key}__inherits__${lower(parent)}"
        inherited_role = parent
        holder_role    = role.name
      }
    ]
  ])
  role_inheritance_map = { for entry in local.role_inheritance_flat : entry.key => entry }

  # ── Flatten: one (role, schema) pair per schema each role covers ───────────

  role_schema_flat = flatten([
    for role_key, role in local.role_map : [
      for schema in try(role.schemas, []) : {
        key            = "${role_key}__${lower(schema)}"
        role_name      = role.name
        database       = role.database
        schema_fqn     = "${role.database}.${schema}"
        grant_template = role.grant_template
      }
    ]
  ])
  role_schema_map = { for entry in local.role_schema_flat : entry.key => entry }

  # ── Grant template filters ─────────────────────────────────────────────────

  # DEVELOPER: all_privileges on schemas + ownership of future objects (can DROP what they create)
  developer_role_schemas = {
    for k, v in local.role_schema_map : k => v
    if v.grant_template == "DEVELOPER"
  }

  # DEVELOPER roles themselves (per role) — for account-level grants like EXECUTE TASK
  developer_roles = { for k, v in local.role_map : k => v if v.grant_template == "DEVELOPER" }

  # SVC: USAGE + explicit DML only — no ownership, service accounts must not drop objects
  svc_role_schemas = {
    for k, v in local.role_schema_map : k => v
    if v.grant_template == "SVC"
  }

  # READER: USAGE on schemas, SELECT on future tables/views
  read_role_schemas = {
    for k, v in local.role_schema_map : k => v
    if v.grant_template == "READER"
  }

  # ── Flatten: one (storage_integration, role) pair per granted_to_roles entry

  storage_integration_role_flat = flatten([
    for int_key, integration in local.storage_integration_map : [
      for role in try(integration.granted_to_roles, []) : {
        key              = "${int_key}__${lower(role)}"
        integration_name = integration.name
        role_name        = role
      }
    ]
  ])
  storage_integration_role_map = { for entry in local.storage_integration_role_flat : entry.key => entry }
}
