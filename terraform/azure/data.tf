data "azurerm_subscription" "current" {}

# Created by the bootstrap (docs/operations/azure.md): the Terraform service
# principal is scoped to it and cannot create it.
data "azurerm_resource_group" "homelab" {
  name = local.resource_group
}
