resource "authentik_provider_oauth2" "oidc" {
  for_each           = local.oidc_apps
  name               = each.key
  client_id          = each.key
  client_type        = each.value.confidential ? "confidential" : "public"
  client_secret      = each.value.confidential ? var.oidc_client_secrets[each.key] : null
  grant_types        = ["authorization_code", "refresh_token"]
  authorization_flow = data.authentik_flow.implicit_consent.id
  invalidation_flow  = data.authentik_flow.invalidation.id
  signing_key        = data.authentik_certificate_key_pair.default.id
  property_mappings  = data.authentik_property_mapping_provider_scope.oidc.ids
  allowed_redirect_uris = [
    for url in each.value.redirect_uris : {
      matching_mode     = "strict"
      redirect_uri_type = "authorization"
      url               = url
    }
  ]
}

resource "authentik_application" "oidc" {
  for_each          = local.oidc_apps
  name              = each.value.name
  slug              = each.key
  protocol_provider = authentik_provider_oauth2.oidc[each.key].id
  meta_launch_url   = "https://${each.value.host}"
}

resource "authentik_policy_binding" "oidc_admins" {
  for_each = local.oidc_apps
  target   = authentik_application.oidc[each.key].uuid
  group    = authentik_group.homelab_admins.id
  order    = 0
}

moved {
  from = authentik_provider_oauth2.grafana
  to   = authentik_provider_oauth2.oidc["grafana"]
}

moved {
  from = authentik_application.grafana
  to   = authentik_application.oidc["grafana"]
}

moved {
  from = authentik_policy_binding.grafana_admins
  to   = authentik_policy_binding.oidc_admins["grafana"]
}
