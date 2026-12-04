locals {
  resource_group = "rg-homelab"

  # Vault names are global; a suffix derived from the subscription keeps the
  # name stable across runs without a random provider.
  key_vault_name = "kv-homelab-${substr(sha1(data.azurerm_subscription.current.subscription_id), 0, 6)}"
}
