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

    wolf-den = {
      name                  = "Wolf Den"
      host                  = "wolf-den.lan.thalespm.me"
      skip_path_regex       = null
      intercept_header_auth = true
      send_basic_auth       = false
    }

    # rclone's rc API (and its GUI) only speaks HTTP basic auth.
    rclone = {
      name                  = "rclone"
      host                  = "rclone.lan.thalespm.me"
      skip_path_regex       = null
      intercept_header_auth = false
      send_basic_auth       = true
    }
  }

  # Apps with native OIDC; the app keeps its local login. confidential = the
  # app needs a client secret (kv/hosts/urahara/<key>-oidc, var.oidc_client_secrets).
  oidc_apps = {
    grafana = {
      name         = "Grafana"
      host         = "grafana.lan.thalespm.me"
      confidential = false
      redirect_uris = [
        "https://grafana.lan.thalespm.me/login/generic_oauth",
      ]
    }

    argocd = {
      name         = "Argo CD"
      host         = "argocd.lan.thalespm.me"
      confidential = false
      redirect_uris = [
        "https://argocd.lan.thalespm.me/auth/callback",
      ]
    }

    komodo = {
      name         = "Komodo"
      host         = "komodo.lan.thalespm.me"
      confidential = false
      redirect_uris = [
        "https://komodo.lan.thalespm.me/auth/oidc/callback",
      ]
    }

    # Public app; also used by people outside homelab-admins, who keep their
    # local login. app.immich:// is the mobile app's callback.
    immich = {
      name         = "Immich"
      host         = "immich.thalespm.me"
      confidential = true
      redirect_uris = [
        "https://immich.thalespm.me/auth/login",
        "https://immich.thalespm.me/user-settings",
        "https://immich.lan.thalespm.me/auth/login",
        "https://immich.lan.thalespm.me/user-settings",
        "app.immich:///oauth-callback",
      ]
    }

    # Secret in kv/hosts/zangetsu/openbao-oidc; OpenBao's side is set by hand
    # (docs/services/openbao/README.md). Second URI: `bao login -method=oidc`.
    openbao = {
      name         = "OpenBao"
      host         = "bao.lan.thalespm.me"
      confidential = true
      redirect_uris = [
        "https://bao.lan.thalespm.me/ui/vault/auth/oidc/oidc/callback",
        "http://localhost:8250/oidc/callback",
      ]
    }

    paperless = {
      name         = "Paperless-ngx"
      host         = "paperless.lan.thalespm.me"
      confidential = true
      redirect_uris = [
        "https://paperless.lan.thalespm.me/accounts/oidc/authentik/login/callback/",
      ]
    }

    stirling = {
      name         = "Stirling-PDF"
      host         = "stirling.lan.thalespm.me"
      confidential = true
      redirect_uris = [
        "https://stirling.lan.thalespm.me/login/oauth2/code/authentik",
      ]
    }

    tandoor = {
      name         = "Tandoor"
      host         = "tandoor.thalespm.me"
      confidential = true
      redirect_uris = [
        "https://tandoor.thalespm.me/accounts/oidc/authentik/login/callback/",
        "https://tandoor.lan.thalespm.me/accounts/oidc/authentik/login/callback/",
      ]
    }
  }
}
