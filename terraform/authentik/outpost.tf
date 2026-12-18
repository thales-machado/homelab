# The embedded outpost (inside authentik-server) answers Traefik's forward-auth.
import {
  to = authentik_outpost.embedded
  id = "dc67c3de-f88b-4d08-a2ce-fd8056498937"
}

resource "authentik_outpost" "embedded" {
  name               = "authentik Embedded Outpost"
  type               = "proxy"
  protocol_providers = [for p in authentik_provider_proxy.forward_auth : p.id]
}
