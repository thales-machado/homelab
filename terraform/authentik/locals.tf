locals {
  # Apps with no OIDC of their own, behind Traefik's authentik@docker middleware.
  # skip_path_regex: paths that machines call and that carry their own secret.
  # intercept_header_auth = false when the app's own basic auth must reach it.
  forward_auth_apps = {
    dozzle = {
      name                  = "Dozzle"
      host                  = "dozzle.lan.thalespm.me"
      skip_path_regex       = null
      intercept_header_auth = true
    }

    homepage = {
      name                  = "Homepage"
      host                  = "homepage.lan.thalespm.me"
      skip_path_regex       = null
      intercept_header_auth = true
    }

    scrutiny = {
      name                  = "Scrutiny"
      host                  = "scrutiny.lan.thalespm.me"
      skip_path_regex       = null
      intercept_header_auth = true
    }

    healthchecks = {
      name                  = "Healthchecks"
      host                  = "healthchecks.lan.thalespm.me"
      skip_path_regex       = "^/(ping|api)/"
      intercept_header_auth = true
    }

    dockflare = {
      name                  = "DockFlare"
      host                  = "dockflare.lan.thalespm.me"
      skip_path_regex       = null
      intercept_header_auth = true
    }

    traefik = {
      name                  = "Traefik"
      host                  = "traefik.lan.thalespm.me"
      skip_path_regex       = null
      intercept_header_auth = true
    }

    # Dagu's own SSO (OIDC or proxy headers) needs a paid license: its basic
    # auth stays behind this one, so its Authorization header must pass through.
    dagu = {
      name                  = "Dagu"
      host                  = "dagu.lan.thalespm.me"
      skip_path_regex       = null
      intercept_header_auth = false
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
