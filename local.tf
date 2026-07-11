locals {
  # One env per run: the target database is derived from SF_ENV (DEV/QA/PROD), so the
  # same manifests deploy to DEV_DB / QA_DB / PROD_DB. Object `database` fields in the
  # manifests are overridden with this; SQL bodies get DEV_DB -> env_db substituted in main.tf.
  env_db = "${upper(var.SF_ENV)}_DB"

  tables         = jsondecode(file("${path.module}/resources/tables.json"))["tables"]
  table_map      = { for k, v in local.tables : k => merge(v, { database = local.env_db }) if try(v["is_active"], false) == true }

  procedures     = jsondecode(file("${path.module}/resources/procedures.json"))["procedures"]
  procedures_map = { for k, v in local.procedures : k => merge(v, { database = local.env_db }) if try(v["is_active"], false) == true }

  views          = jsondecode(file("${path.module}/resources/views.json"))["views"]
  view_map       = { for k, v in local.views : k => merge(v, { database = local.env_db }) if try(v["is_active"], false) == true }

  m_views        = jsondecode(file("${path.module}/resources/views.json"))["m_views"]
  m_view_map     = { for k, v in local.m_views : k => merge(v, { database = local.env_db }) if try(v["is_active"], false) == true }

  p_functions    = jsondecode(file("${path.module}/resources/functions.json"))["p_functions"]
  p_function_map = { for k, v in local.p_functions : k => merge(v, { database = local.env_db }) if try(v["is_active"], false) == true }

  # Stages have explicit per-env entries in stages.json; keep only the current env's
  # (they carry their own database, so no override — just filter to this environment).
  stages    = jsondecode(file("${path.module}/resources/stages.json"))["stages"]
  stage_map = { for k, v in local.stages : k => v if try(v["is_active"], false) == true && v["database"] == local.env_db }
}
