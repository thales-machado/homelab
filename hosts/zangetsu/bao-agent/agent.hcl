# bao-agent on zangetsu (docker/services/platform/security/bao-agent/). One
# template per migrated service; the rest of env/ still comes from
# scripts/setup/split-env.sh, which skips any service with a template here.
vault {
  address = "https://bao.lan.thalespm.me"
}

auto_auth {
  method "approle" {
    namespace = "homelab"
    config = {
      role_id_file_path                   = "/auth/role_id"
      secret_id_file_path                 = "/auth/secret_id"
      remove_secret_id_file_after_reading = false
    }
  }
}

template_config {
  # Keep serving the files already on disk if OpenBao is down at start.
  exit_on_retry_failure         = false
  static_secret_render_interval = "5m"
}


template {
  source      = "/config/templates/dagu.env.ctmpl"
  destination = "/env/dagu.env"
  perms       = "0600"
}

template {
  source      = "/config/templates/pi-hole.env.ctmpl"
  destination = "/env/pi-hole.env"
  perms       = "0600"
}

template {
  source      = "/config/templates/nebula-sync.env.ctmpl"
  destination = "/env/nebula-sync.env"
  perms       = "0600"
}

template {
  source      = "/config/templates/watchtower.env.ctmpl"
  destination = "/env/watchtower.env"
  perms       = "0600"
}

template {
  source      = "/config/templates/grafana.env.ctmpl"
  destination = "/env/grafana.env"
  perms       = "0600"
}

template {
  source      = "/config/templates/healthchecks.env.ctmpl"
  destination = "/env/healthchecks.env"
  perms       = "0600"
}

template {
  source      = "/config/templates/tailscale.env.ctmpl"
  destination = "/env/tailscale.env"
  perms       = "0600"
}

template {
  source      = "/config/templates/cloudflared-agent.env.ctmpl"
  destination = "/env/cloudflared-agent.env"
  perms       = "0600"
}

template {
  source      = "/config/templates/traefik.env.ctmpl"
  destination = "/env/traefik.env"
  perms       = "0600"
}

template {
  source      = "/config/templates/unpoller.env.ctmpl"
  destination = "/env/unpoller.env"
  perms       = "0600"
}

template {
  source      = "/config/templates/homepage.env.ctmpl"
  destination = "/env/homepage.env"
  perms       = "0600"
}

template {
  source      = "/config/templates/dockflare.env.ctmpl"
  destination = "/env/dockflare.env"
  perms       = "0600"
}

template {
  source      = "/config/templates/authentik.env.ctmpl"
  destination = "/env/authentik.env"
  perms       = "0600"
}

template {
  source      = "/config/templates/vaultwarden.env.ctmpl"
  destination = "/env/vaultwarden.env"
  perms       = "0600"
}

template {
  source      = "/config/templates/ops-postgres.env.ctmpl"
  destination = "/env/ops-postgres.env"
  perms       = "0600"
}

template {
  source      = "/config/templates/ops-authentik.env.ctmpl"
  destination = "/env/ops-authentik.env"
  perms       = "0600"
}

template {
  source      = "/config/templates/ops-healthchecks.env.ctmpl"
  destination = "/env/ops-healthchecks.env"
  perms       = "0600"
}

# Database passwords: 0600 like the env files. postgres-exporter runs as
# keydrop (user 1000:1000 in its fragment) to read it.
template {
  source      = "/config/templates/postgres_exporter.yml.ctmpl"
  destination = "/out/postgres-exporter/postgres_exporter.yml"
  perms       = "0600"
}
