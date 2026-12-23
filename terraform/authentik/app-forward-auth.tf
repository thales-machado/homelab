resource "authentik_provider_proxy" "forward_auth" {
  for_each                      = local.forward_auth_apps
  name                          = each.key
  mode                          = "forward_single"
  external_host                 = "https://${each.value.host}"
  skip_path_regex               = each.value.skip_path_regex
  intercept_header_auth         = each.value.intercept_header_auth
  basic_auth_enabled            = each.value.send_basic_auth
  basic_auth_username_attribute = each.value.send_basic_auth ? "${each.key}_username" : null
  basic_auth_password_attribute = each.value.send_basic_auth ? "${each.key}_password" : null
  authorization_flow            = data.authentik_flow.implicit_consent.id
  invalidation_flow             = data.authentik_flow.invalidation.id
}

resource "authentik_application" "forward_auth" {
  for_each          = local.forward_auth_apps
  name              = each.value.name
  slug              = each.key
  protocol_provider = authentik_provider_proxy.forward_auth[each.key].id
  meta_launch_url   = "https://${each.value.host}"
}

resource "authentik_policy_binding" "forward_auth_admins" {
  for_each = local.forward_auth_apps
  target   = authentik_application.forward_auth[each.key].uuid
  group    = authentik_group.homelab_admins.id
  order    = 0
}

moved {
  from = authentik_provider_proxy.dozzle
  to   = authentik_provider_proxy.forward_auth["dozzle"]
}

moved {
  from = authentik_application.dozzle
  to   = authentik_application.forward_auth["dozzle"]
}

moved {
  from = authentik_policy_binding.dozzle_admins
  to   = authentik_policy_binding.forward_auth_admins["dozzle"]
}
