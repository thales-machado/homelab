terraform {
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
    time = {
      source  = "hashicorp/time"
      version = "~> 0.13"
    }
  }
}

# ARM_* from tf(): a service principal with a certificate, scoped to the
# resource group; it cannot register providers (docs/operations/azure.md).
provider "azurerm" {
  features {}
  resource_provider_registrations = "none"
}
