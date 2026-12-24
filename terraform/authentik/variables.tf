variable "oidc_client_secrets" {
  description = "Client secret per confidential OIDC app, from kv/hosts/urahara/<app>-oidc (ops-authentik.env)."
  type        = map(string)
  sensitive   = true
  default     = {}
}
