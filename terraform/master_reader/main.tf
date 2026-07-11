terraform {
  required_providers {
    snowflake = { source = "Snowflake-Labs/snowflake"; version = "~> 0.99" }
  }
  backend "azurerm" {
    resource_group_name  = "snowops-tfstate-rg"
    storage_account_name = "snowopstfstate"
    container_name       = "tfstate"
    key                  = "snowflake/rbac/master/terraform.tfstate"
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

# Cross-environment read access across DEV, QA and PROD (CNS layer only)
resource "snowflake_role" "master_reader" {
  name    = "MASTER_READER"
  comment = "Read access to CNS schema across all environments"
}

resource "snowflake_role_grants" "master_inherits_dev"  { role_name = "DEV_READER";  roles = [snowflake_role.master_reader.name] }
resource "snowflake_role_grants" "master_inherits_qa"   { role_name = "QA_READER";   roles = [snowflake_role.master_reader.name] }
resource "snowflake_role_grants" "master_inherits_prod" { role_name = "PROD_READER"; roles = [snowflake_role.master_reader.name] }
