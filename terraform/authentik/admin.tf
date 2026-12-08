# Superusers (akadmin) log in only from the house or Tailscale: a login that
# came through the Cloudflare tunnel carries Cf-Connecting-Ip (ADR 0003).
resource "authentik_stage_deny" "superuser_from_internet" {
  name         = "deny-superuser-from-internet"
  deny_message = "Admin login is only allowed from the home network."
}

resource "authentik_policy_expression" "superuser_from_internet" {
  name       = "superuser-from-internet"
  expression = local.superuser_from_internet
}

# Order 15: after identification (10), before the password stage (20).
resource "authentik_flow_stage_binding" "superuser_from_internet" {
  target               = data.authentik_flow.authentication.id
  stage                = authentik_stage_deny.superuser_from_internet.id
  order                = 15
  evaluate_on_plan     = false
  re_evaluate_policies = true
}

resource "authentik_policy_binding" "superuser_from_internet" {
  target = authentik_flow_stage_binding.superuser_from_internet.id
  policy = authentik_policy_expression.superuser_from_internet.id
  order  = 0
}
