# Custom WAF rules of thalespm.me, made in the dashboard until 2026-12-06 and
# imported unchanged (ruleset 8339c2387eaa402e9c467d926c3dc1f0). Edit them
# here: a change in the dashboard is drift that the next plan reverts. The order matters: the skip runs before the block.

resource "cloudflare_ruleset" "thalespm_me_waf" {
  zone_id = data.cloudflare_zone.thalespm_me.zone_id
  name    = "default"
  kind    = "zone"
  phase   = "http_request_firewall_custom"

  rules = [
    {
      # Stone's PIX webhook (n8n) and GitHub's Komodo webhook come from
      # outside Brazil and from bots: they skip the block below and the bot
      # checks.
      description = "Skip - Stone PIX Webhook"
      action      = "skip"
      enabled     = true
      expression  = "(http.host eq \"n8n.thalespm.me\" and http.request.uri.path contains \"/webhook/\") or (http.host eq \"komodo.thalespm.me\" and http.request.uri.path contains \"/listener/\")"
      action_parameters = {
        ruleset  = "current"
        phases   = ["http_request_sbfm", "http_request_firewall_managed"]
        products = ["waf", "zoneLockdown", "uaBlock", "bic", "hot", "securityLevel"]
      }
      logging = {
        enabled = true
      }
    },
    {
      # oidc.thalespm.me is the seireitei OIDC issuer (oidc-issuer.tf):
      # Microsoft Entra ID fetches its JWKS from Azure datacenters outside
      # Brazil to validate the cluster's tokens. Without this exception
      # OpenBao cannot unseal (AADSTS50166); docs/services/openbao/README.md.
      description = "Geo Block - Outside Brazil"
      action      = "block"
      enabled     = true
      expression  = "(ip.src.country ne \"BR\" and not (http.host eq \"oidc.thalespm.me\" and http.request.method eq \"GET\"))"
    },
  ]
}
