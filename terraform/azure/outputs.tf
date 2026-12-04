output "resource_group_id" {
  value = data.azurerm_resource_group.homelab.id
}

# OpenBao's seal "azurekeyvault" stanza needs the vault and the key name.
output "key_vault_name" {
  value = azurerm_key_vault.homelab.name
}

output "key_vault_uri" {
  value = azurerm_key_vault.homelab.vault_uri
}

output "openbao_unseal_key_name" {
  value = azurerm_key_vault_key.openbao_unseal.name
}
