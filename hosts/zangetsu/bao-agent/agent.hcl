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
