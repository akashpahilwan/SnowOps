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
  role                   = "SYSADMIN"

  # Several v2 resources are still gated behind preview flags in ~> 2.18.
  preview_features_enabled = [
    "snowflake_storage_integration_resource",
    "snowflake_network_rule_resource",
  ]
}

# ── Databases ─────────────────────────────────────────────────────────────────

resource "snowflake_database" "db" {
  for_each = local.db_map
  name     = each.value.name
  comment  = each.value.comment
}

# ── Schemas ───────────────────────────────────────────────────────────────────

resource "snowflake_schema" "schema" {
  for_each   = local.db_schema_map
  database   = each.value.database
  name       = each.value.schema
  depends_on = [snowflake_database.db]
}

# ── Warehouses ────────────────────────────────────────────────────────────────

resource "snowflake_warehouse" "wh" {
  for_each     = local.wh_map
  name         = each.value.name
  warehouse_size = each.value.size
  auto_suspend = each.value.auto_suspend
  auto_resume  = true
  comment      = each.value.comment
}

# ── Account Roles ─────────────────────────────────────────────────────────────

resource "snowflake_account_role" "role" {
  for_each = local.role_map
  name     = each.value.name
  comment  = each.value.comment
}

# ── Role Hierarchy ────────────────────────────────────────────────────────────

resource "snowflake_grant_account_role" "inheritance" {
  for_each         = local.role_inheritance_map
  role_name        = each.value.inherited_role # GRANT this role ...
  parent_role_name = each.value.holder_role     # ... TO this one, which then inherits it
  depends_on       = [snowflake_account_role.role]
}

# ── Database USAGE — all roles ─────────────────────────────────────────────────

resource "snowflake_grant_privileges_to_account_role" "db_usage" {
  for_each          = local.role_map
  account_role_name = each.value.name
  privileges        = ["USAGE"]
  on_account_object {
    object_type = "DATABASE"
    object_name = each.value.database
  }
  depends_on = [snowflake_account_role.role, snowflake_database.db]
}

# ── Warehouse USAGE — all roles ────────────────────────────────────────────────

resource "snowflake_grant_privileges_to_account_role" "wh_usage" {
  for_each          = local.role_map
  account_role_name = each.value.name
  privileges        = ["USAGE"]
  on_account_object {
    object_type = "WAREHOUSE"
    object_name = each.value.warehouse
  }
  depends_on = [snowflake_account_role.role, snowflake_warehouse.wh]
}

# ── Schema grants — DEVELOPER ─────────────────────────────────────────────────
# all_privileges covers every CREATE type (TABLE, VIEW, PROCEDURE, FUNCTION,
# STREAM, TASK, PIPE, STAGE, SEQUENCE, ALERT, DYNAMIC TABLE, …)
# ADMIN gets schema access through role inheritance from DEVELOPER

resource "snowflake_grant_privileges_to_account_role" "schema_developer" {
  for_each          = local.developer_role_schemas
  account_role_name = each.value.role_name
  all_privileges    = true
  on_schema {
    schema_name = each.value.schema_fqn
  }
  depends_on = [snowflake_account_role.role, snowflake_schema.schema]
}

# ── DEVELOPER: EXECUTE TASK (account-level) ───────────────────────────────────
# Lets the developer role own + RESUME tasks (deploy_tasks.py runs as <ENV>_DEVELOPER).
# SVC deliberately cannot (no CREATE/EXECUTE); SYSADMIN grants this via MANAGE GRANTS.

resource "snowflake_grant_privileges_to_account_role" "developer_execute_task" {
  for_each          = local.developer_roles
  account_role_name = each.value.name
  privileges        = ["EXECUTE TASK"]
  on_account        = true
  depends_on        = [snowflake_account_role.role]
}

# ── Schema grants — SVC ───────────────────────────────────────────────────────

resource "snowflake_grant_privileges_to_account_role" "schema_svc" {
  for_each          = local.svc_role_schemas
  account_role_name = each.value.role_name
  privileges        = ["USAGE"]
  on_schema {
    schema_name = each.value.schema_fqn
  }
  depends_on = [snowflake_account_role.role, snowflake_schema.schema]
}

# ── Schema grants — READER ────────────────────────────────────────────────────

resource "snowflake_grant_privileges_to_account_role" "schema_read" {
  for_each          = local.read_role_schemas
  account_role_name = each.value.role_name
  privileges        = ["USAGE"]
  on_schema {
    schema_name = each.value.schema_fqn
  }
  depends_on = [snowflake_account_role.role, snowflake_schema.schema]
}

# ── DEVELOPER: ownership of future objects (enables DROP) ─────────────────────
# The role that owns an object is the only one that can drop it in Snowflake.
# Granting future ownership means any object DEVELOPER creates is owned by that
# role, so DROP TABLE / DROP VIEW / DROP PROCEDURE all work without SYSADMIN.

resource "snowflake_grant_ownership" "developer_future_tables" {
  for_each          = local.developer_role_schemas
  account_role_name = each.value.role_name
  on {
    future {
      object_type_plural = "TABLES"
      in_schema          = each.value.schema_fqn
    }
  }
  depends_on = [snowflake_account_role.role, snowflake_schema.schema]
}

resource "snowflake_grant_ownership" "developer_future_views" {
  for_each          = local.developer_role_schemas
  account_role_name = each.value.role_name
  on {
    future {
      object_type_plural = "VIEWS"
      in_schema          = each.value.schema_fqn
    }
  }
  depends_on = [snowflake_account_role.role, snowflake_schema.schema]
}

resource "snowflake_grant_ownership" "developer_future_procedures" {
  for_each          = local.developer_role_schemas
  account_role_name = each.value.role_name
  on {
    future {
      object_type_plural = "PROCEDURES"
      in_schema          = each.value.schema_fqn
    }
  }
  depends_on = [snowflake_account_role.role, snowflake_schema.schema]
}

resource "snowflake_grant_ownership" "developer_future_functions" {
  for_each          = local.developer_role_schemas
  account_role_name = each.value.role_name
  on {
    future {
      object_type_plural = "FUNCTIONS"
      in_schema          = each.value.schema_fqn
    }
  }
  depends_on = [snowflake_account_role.role, snowflake_schema.schema]
}

# ── DEVELOPER: ALL PRIVILEGES on existing objects in each schema ───────────────
# Covers tables/views that were created before future-ownership was set,
# e.g. those managed by Terraform itself (owned by SYSADMIN).

resource "snowflake_grant_privileges_to_account_role" "developer_all_existing_tables" {
  for_each          = local.developer_role_schemas
  account_role_name = each.value.role_name
  all_privileges    = true
  on_schema_object {
    all {
      object_type_plural = "TABLES"
      in_schema          = each.value.schema_fqn
    }
  }
  depends_on = [snowflake_account_role.role, snowflake_schema.schema]
}

resource "snowflake_grant_privileges_to_account_role" "developer_all_existing_views" {
  for_each          = local.developer_role_schemas
  account_role_name = each.value.role_name
  all_privileges    = true
  on_schema_object {
    all {
      object_type_plural = "VIEWS"
      in_schema          = each.value.schema_fqn
    }
  }
  depends_on = [snowflake_account_role.role, snowflake_schema.schema]
}

# ── SVC: DML on future and existing tables ────────────────────────────────────

resource "snowflake_grant_privileges_to_account_role" "svc_future_tables" {
  for_each          = local.svc_role_schemas
  account_role_name = each.value.role_name
  privileges        = ["SELECT", "INSERT", "UPDATE", "DELETE", "TRUNCATE"]
  on_schema_object {
    future {
      object_type_plural = "TABLES"
      in_schema          = each.value.schema_fqn
    }
  }
  depends_on = [snowflake_account_role.role, snowflake_schema.schema]
}

resource "snowflake_grant_privileges_to_account_role" "svc_future_views" {
  for_each          = local.svc_role_schemas
  account_role_name = each.value.role_name
  privileges        = ["SELECT"]
  on_schema_object {
    future {
      object_type_plural = "VIEWS"
      in_schema          = each.value.schema_fqn
    }
  }
  depends_on = [snowflake_account_role.role, snowflake_schema.schema]
}

# ── READER: SELECT on tables + views (existing + future), for the role's schemas ─

resource "snowflake_grant_privileges_to_account_role" "future_tables_read" {
  for_each          = local.read_role_schemas
  account_role_name = each.value.role_name
  privileges        = ["SELECT"]
  on_schema_object {
    future {
      object_type_plural = "TABLES"
      in_schema          = each.value.schema_fqn
    }
  }
  depends_on = [snowflake_account_role.role, snowflake_schema.schema]
}

resource "snowflake_grant_privileges_to_account_role" "future_views_read" {
  for_each          = local.read_role_schemas
  account_role_name = each.value.role_name
  privileges        = ["SELECT"]
  on_schema_object {
    future {
      object_type_plural = "VIEWS"
      in_schema          = each.value.schema_fqn
    }
  }
  depends_on = [snowflake_account_role.role, snowflake_schema.schema]
}

# Existing objects too — future grants don't cover objects created before this grant.
resource "snowflake_grant_privileges_to_account_role" "existing_tables_read" {
  for_each          = local.read_role_schemas
  account_role_name = each.value.role_name
  privileges        = ["SELECT"]
  on_schema_object {
    all {
      object_type_plural = "TABLES"
      in_schema          = each.value.schema_fqn
    }
  }
  depends_on = [snowflake_account_role.role, snowflake_schema.schema]
}

resource "snowflake_grant_privileges_to_account_role" "existing_views_read" {
  for_each          = local.read_role_schemas
  account_role_name = each.value.role_name
  privileges        = ["SELECT"]
  on_schema_object {
    all {
      object_type_plural = "VIEWS"
      in_schema          = each.value.schema_fqn
    }
  }
  depends_on = [snowflake_account_role.role, snowflake_schema.schema]
}

# ── Storage Integrations ──────────────────────────────────────────────────────

resource "snowflake_storage_integration" "integration" {
  for_each                  = local.storage_integration_map
  name                      = each.value.name
  type                      = "EXTERNAL_STAGE"
  storage_provider          = each.value.provider
  azure_tenant_id           = try(each.value.azure_tenant_id, null)
  storage_allowed_locations = each.value.allowed_locations
  enabled                   = true
  comment                   = each.value.comment
}

resource "snowflake_grant_privileges_to_account_role" "storage_integration_usage" {
  for_each          = local.storage_integration_role_map
  account_role_name = each.value.role_name
  privileges        = ["USAGE"]
  on_account_object {
    object_type = "INTEGRATION"
    object_name = each.value.integration_name
  }
  depends_on = [snowflake_storage_integration.integration, snowflake_account_role.role]
}

# ── Network Rules ─────────────────────────────────────────────────────────────

resource "snowflake_network_rule" "rule" {
  for_each   = local.network_rule_map
  name       = each.value.name
  database   = each.value.database
  schema     = each.value.schema
  type       = each.value.type
  mode       = each.value.mode
  value_list = each.value.value_list
  comment    = each.value.comment
  depends_on = [snowflake_schema.schema]
}

# ── External Access Integrations ──────────────────────────────────────────────
# NOT managed here: the snowflakedb/snowflake ~> 2.18 provider has no
# external-access-integration resource. These are deployed imperatively by
# deploy_external_access.py (same pattern as Tasks), which reads
# resources/infrastructure/external_access_integrations.json and runs after this
# stack's apply — it references the network rules created above and issues the
# USAGE grants itself.

# ── Future Stage grants — DEVELOPER (ownership → can DROP stages they create) ─

resource "snowflake_grant_ownership" "developer_future_stages" {
  for_each          = local.developer_role_schemas
  account_role_name = each.value.role_name
  on {
    future {
      object_type_plural = "STAGES"
      in_schema          = each.value.schema_fqn
    }
  }
  depends_on = [snowflake_account_role.role, snowflake_schema.schema]
}

# ── Future Stage grants — SVC (USAGE + READ + WRITE, no ownership) ────────────

resource "snowflake_grant_privileges_to_account_role" "svc_future_stages" {
  for_each          = local.svc_role_schemas
  account_role_name = each.value.role_name
  privileges        = ["USAGE", "READ", "WRITE"]
  on_schema_object {
    future {
      object_type_plural = "STAGES"
      in_schema          = each.value.schema_fqn
    }
  }
  depends_on = [snowflake_account_role.role, snowflake_schema.schema]
}

# ── User → Role assignments ───────────────────────────────────────────────────
# Snowflake users must already exist — Terraform assigns roles, not creates users.
# To onboard: add a row to config/user_roles.csv and push.
# To offboard: set is_active to false — Terraform revokes the role on next apply.

resource "snowflake_grant_account_role" "user_role" {
  for_each  = local.user_role_map
  role_name = each.value.role_name
  user_name = each.value.username
  depends_on = [snowflake_account_role.role]
}

# ── MASTER_READER — cross-env reader (ALL schemas, ALL environments) ──────────
# Aggregates the per-env READER roles. Since those readers now cover every schema
# of their env DB, MASTER_READER reads all layers (incl. RAW) across DEV/QA/PROD.
# Intentional (owner's decision) — broader than a CNS-only reader.

resource "snowflake_account_role" "master_reader" {
  name    = "MASTER_READER"
  comment = "Read-only across all schemas and environments (aggregates the env READER roles)"
}

resource "snowflake_grant_account_role" "master_inherits_readers" {
  for_each = {
    for k, v in local.role_map : k => v
    if v.grant_template == "READER"
  }
  role_name        = each.value.name
  parent_role_name = snowflake_account_role.master_reader.name
  depends_on       = [snowflake_account_role.role]
}
