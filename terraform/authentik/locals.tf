locals {
  # Apps behind Traefik's authentik@docker middleware; the per-app fields are
  # explained in docs/services/authentik/README.md ("Protecting an app").
  forward_auth_apps = {
    dozzle = {
      name                  = "Dozzle"
      host                  = "dozzle.lan.thalespm.me"
      skip_path_regex       = null
      intercept_header_auth = true
      send_basic_auth       = false
    }

    homepage = {
      name                  = "Homepage"
      host                  = "homepage.lan.thalespm.me"
      skip_path_regex       = null
      intercept_header_auth = true
      send_basic_auth       = false
    }

    scrutiny = {
      name                  = "Scrutiny"
      host                  = "scrutiny.lan.thalespm.me"
      skip_path_regex       = null
      intercept_header_auth = true
      send_basic_auth       = false
    }

    healthchecks = {
      name                  = "Healthchecks"
      host                  = "healthchecks.lan.thalespm.me"
      skip_path_regex       = "^/(ping|api)/"
      intercept_header_auth = true
      send_basic_auth       = false
    }

    dockflare = {
      name                  = "DockFlare"
      host                  = "dockflare.lan.thalespm.me"
      skip_path_regex       = null
      intercept_header_auth = true
      send_basic_auth       = false
    }

    traefik = {
      name                  = "Traefik"
      host                  = "traefik.lan.thalespm.me"
      skip_path_regex       = null
      intercept_header_auth = true
      send_basic_auth       = false
    }

    # Dagu's own SSO (OIDC or proxy headers) needs a paid license: Authentik
    # sends Dagu's basic auth instead (router uses authentik-basic@docker).
    dagu = {
      name                  = "Dagu"
      host                  = "dagu.lan.thalespm.me"
      skip_path_regex       = null
      intercept_header_auth = false
      send_basic_auth       = true
    }

    rclone = {
      name                  = "rclone"
      host                  = "rclone.lan.thalespm.me"
      skip_path_regex       = null
      intercept_header_auth = true
      send_basic_auth       = false
    }

    stirling = {
      name                  = "Stirling-PDF"
      host                  = "stirling.lan.thalespm.me"
      skip_path_regex       = null
      intercept_header_auth = true
      send_basic_auth       = false
    }

    wolf = {
      name                  = "Wolf"
      host                  = "wolf.lan.thalespm.me"
      skip_path_regex       = null
      intercept_header_auth = true
      send_basic_auth       = false
    }
  }

  # Apps with native OIDC: public client with PKCE (no secret to store), the
  # app keeps its local login as break-glass.
  oidc_apps = {
    grafana = {
      name          = "Grafana"
      host          = "grafana.lan.thalespm.me"
      redirect_path = "/login/generic_oauth"
    }

    komodo = {
      name          = "Komodo"
      host          = "komodo.lan.thalespm.me"
      redirect_path = "/auth/oidc/callback"
    }
  }
}
