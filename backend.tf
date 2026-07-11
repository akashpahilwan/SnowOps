terraform {
  backend "azurerm" {
    resource_group_name  = "snowops-tfstate-rg"
    storage_account_name = "snowopstfstate"
    container_name       = "tfstate"
    key                  = "snowflake/objects/terraform.tfstate"
  }
}
