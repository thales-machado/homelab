# Public OIDC discovery for the seireitei service-account issuer, so Entra ID can
# validate the cluster's tokens (Workload Identity Federation, plan item 08).
# Only public material: the discovery document and the JWKS (public keys) come
# from oidc/ next to this file, regenerated with `kubectl get --raw /openid/v1/jwks`
# whenever the service-account signing key changes.
resource "cloudflare_workers_script" "oidc_issuer" {
  account_id  = var.cloudflare_account_id
  script_name = "seireitei-oidc-issuer"
  main_module = "worker.js"
  content = templatefile("${path.module}/oidc-issuer.js.tftpl", {
    discovery = file("${path.module}/oidc/openid-configuration.json")
    jwks      = file("${path.module}/oidc/jwks.json")
  })
}

resource "cloudflare_workers_custom_domain" "oidc_issuer" {
  account_id = var.cloudflare_account_id
  zone_id    = data.cloudflare_zone.thalespm_me.zone_id
  hostname   = local.oidc_issuer_hostname
  service    = cloudflare_workers_script.oidc_issuer.script_name
}
