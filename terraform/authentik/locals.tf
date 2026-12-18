locals {
  # Apps with no OIDC of their own, behind Traefik's authentik@docker middleware.
  # skip_path_regex: paths that machines call and that carry their own secret.
  forward_auth_apps = {
    dozzle = {
      name            = "Dozzle"
      host            = "dozzle.lan.thalespm.me"
      skip_path_regex = null
    }

    homepage = {
      name            = "Homepage"
      host            = "homepage.lan.thalespm.me"
      skip_path_regex = null
    }

    scrutiny = {
      name            = "Scrutiny"
      host            = "scrutiny.lan.thalespm.me"
      skip_path_regex = null
    }

    healthchecks = {
      name            = "Healthchecks"
      host            = "healthchecks.lan.thalespm.me"
      skip_path_regex = "^/(ping|api)/"
    }

    dockflare = {
      name            = "DockFlare"
      host            = "dockflare.lan.thalespm.me"
      skip_path_regex = null
    }

    traefik = {
      name            = "Traefik"
      host            = "traefik.lan.thalespm.me"
      skip_path_regex = null
    }
  }
}
