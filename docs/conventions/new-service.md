# Service templates

| Type | DockFlare labels + `depends_on: dockflare` | `pihole-dns.yaml` + Traefik labels |
|---|---|---|
| Private (`*.lan.thalespm.me`) | No | Yes |
| Public (`*.thalespm.me`) | Yes | No |
| Both | Yes | Yes (same container/port as the DockFlare labels) |

Full skeletons (private/public/both/webhook) live in `.claude/commands/new-service.md`, the `/new-service` command.

Common base: resource limits, `TZ=${TZ}`, `env_file: ${HOMELAB_ENV}` if it uses secrets, bind mount under `/opt/apps/<name>/`, only a reference to `cloudflare-net`. Fragment path: `docker/services/<category>/<name>/<name>.yaml`; exporters go in `docker/services/observability/metrics/exporters/<name>/` and get a scrape job, with no Traefik, DNS, DockFlare or Homepage entry.

A one-shot init step uses `profiles: init` (run once by hand), not `depends_on: service_completed_successfully`: the latter forces every stack start to wait on it and leaves it `Exited(0)` forever, cluttering Komodo with no native way to hide it (used by `dockflare.yaml`/`dockflare-agent.yaml`).

Private service on zangetsu:

```yaml
services:
  <name>:
    image: <image>:latest
    container_name: <name>
    restart: unless-stopped
    cpus: 0.50
    mem_limit: 256m
    pids_limit: 64
    env_file:
      - ${HOMELAB_ENV}
    environment:
      - TZ=${TZ}
    volumes:
      - /opt/apps/<name>:/data
    networks:
      - cloudflare-net
    labels:
      com.centurylinklabs.watchtower.enable: "true"   # omit for a pinned tag
      traefik.enable: "true"
      traefik.http.routers.<name>.rule: "Host(`<name>.lan.thalespm.me`)"
      traefik.http.routers.<name>.entrypoints: "websecure"
      traefik.http.routers.<name>.tls.certresolver: "cloudflare"
      traefik.http.routers.<name>.middlewares: "crowdsec@file,security-headers@file"
      traefik.http.services.<name>.loadbalancer.server.port: "<port>"
```

`crowdsec@file` must be listed on every router; Traefik has no global "apply to all routers". A private service on another host drops the Traefik labels and follows [Cross-host services](cross-host.md).

Public service: same base plus

```yaml
    depends_on:
      dockflare:
        condition: service_healthy
    labels:
      dockflare.enable: "true"
      dockflare.hostname: "<name>.thalespm.me"
      dockflare.service: "http://<name>:<port>"
      dockflare.access.group: "homelab-admin"   # set explicitly, or omit (see exceptions)
```

Webhook path exempt from Cloudflare Access (rest of the host stays behind MFA):

```yaml
      dockflare.0.hostname: "<name>.thalespm.me"
      dockflare.0.path: "/webhook"
      dockflare.0.service: "http://<name>:<port>"
      dockflare.0.access.group: "public-default-bypass"
```
