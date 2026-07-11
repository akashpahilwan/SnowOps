terraform {
  backend "azurerm" {
    resource_group_name  = "snowops-tfstate-rg"
    storage_account_name = "snowopstfstate"
    container_name       = "tfstate"
    # key is env-scoped, supplied at init so each environment has isolated state:
    #   terraform init -backend-config="key=snowflake/objects/<ENV>/terraform.tfstate"
  }
}
