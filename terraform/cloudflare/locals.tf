locals {
  backup_bucket = "homelab-backup"

  # Served by the Worker in oidc-issuer.tf; must match the kube-apiserver
  # --service-account-issuer (https://<this>/seireitei).
  oidc_issuer_hostname = "oidc.thalespm.me"
}
