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

# Credentials come from the ARM_* variables tf() builds from the host's .env:
# the Terraform service principal signs in with a certificate, never a secret.
# It holds Contributor and RBAC Administrator on the resource group only, and
# Cost Management Contributor on the subscription, so it cannot register
# resource providers: the bootstrap in docs/operations/azure.md does that once.
provider "azurerm" {
  features {}
  resource_provider_registrations = "none"
}
