locals {
  tables         = jsondecode(file("${path.module}/resources/tables.json"))["tables"]
  table_map      = { for k, v in local.tables : k => v if try(v["is_active"], false) == true }

  procedures     = jsondecode(file("${path.module}/resources/procedures.json"))["procedures"]
  procedures_map = { for k, v in local.procedures : k => v if try(v["is_active"], false) == true }

  views          = jsondecode(file("${path.module}/resources/views.json"))["views"]
  view_map       = { for k, v in local.views : k => v if try(v["is_active"], false) == true }

  m_views        = jsondecode(file("${path.module}/resources/views.json"))["m_views"]
  m_view_map     = { for k, v in local.m_views : k => v if try(v["is_active"], false) == true }

  p_functions    = jsondecode(file("${path.module}/resources/functions.json"))["p_functions"]
  p_function_map = { for k, v in local.p_functions : k => v if try(v["is_active"], false) == true }
}
