locals {
  resource_group = "rg-homelab"

  # Vault names are global; a suffix derived from the subscription keeps the
  # name stable across runs without a random provider.
  # Public OIDC issuer of the seireitei service-account tokens (served by
  # terraform/cloudflare/oidc-issuer.tf).
  seireitei_oidc_issuer  = "https://oidc.thalespm.me/seireitei"
  openbao_test_namespace = "openbao-wif-test"

  key_vault_name = "kv-homelab-${substr(sha1(data.azurerm_subscription.current.subscription_id), 0, 6)}"
}
