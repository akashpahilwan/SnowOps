terraform {
  required_providers {
    snowflake = { source = "Snowflake-Labs/snowflake"; version = "~> 0.99" }
  }
  backend "azurerm" {
    resource_group_name  = "snowops-tfstate-rg"
    storage_account_name = "snowopstfstate"
    container_name       = "tfstate"
    key                  = "snowflake/rbac/prod/terraform.tfstate"
  }
}

provider "snowflake" {
  organization_name      = "pahilwanacademy"
  account_name           = var.SF_ACCOUNT_NAME
  user                   = var.SF_USERNAME
  authenticator          = "SNOWFLAKE_JWT"
  private_key            = var.SF_PRIVATE_KEY
  private_key_passphrase = var.SF_PRIVATE_KEY_PASSPHRASE
  role                   = "SYSADMIN"
}

module "database" {
  source        = "../../modules/database"
  database_name = "PROD_DB"
  environment   = "prod"
}

module "warehouse" {
  source         = "../../modules/warehouse"
  warehouse_name = "PROD_WH"
  warehouse_size = "SMALL"
  environment    = "prod"
}

module "roles" {
  source         = "../../modules/roles"
  environment    = "prod"
  database_name  = module.database.database_name
  warehouse_name = module.warehouse.warehouse_name
}
