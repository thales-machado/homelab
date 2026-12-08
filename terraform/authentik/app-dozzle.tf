resource "authentik_provider_proxy" "dozzle" {
  name               = "dozzle"
  mode               = "forward_single"
  external_host      = "https://dozzle.lan.thalespm.me"
  authorization_flow = data.authentik_flow.implicit_consent.id
  invalidation_flow  = data.authentik_flow.invalidation.id
}

resource "authentik_application" "dozzle" {
  name              = "Dozzle"
  slug              = "dozzle"
  protocol_provider = authentik_provider_proxy.dozzle.id
  meta_launch_url   = "https://dozzle.lan.thalespm.me"
}

resource "authentik_policy_binding" "dozzle_admins" {
  target = authentik_application.dozzle.uuid
  group  = authentik_group.homelab_admins.id
  order  = 0
}
