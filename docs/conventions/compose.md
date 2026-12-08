# Compose conventions

## Critical restrictions

- **`komodo-core`/`komodo-periphery` never go in the `include:` of a host's main `compose.yaml`** (see [Komodo deployment](../services/komodo/README.md)).
- Never declare a `networks:` definition block in a service yaml.
- Never use named volumes.
- Never hardcode secrets, and never inject a host's whole `.env` with `env_file`: each fragment gets its own `env/<service>.env` (see [env.md](env.md)).
- New private service → `pihole-dns.yaml` entry + Traefik labels in its own yaml (or a `cross-host.yml` entry if it is not on zangetsu).
- New public service → DockFlare labels + `depends_on: dockflare`, and an explicit reason in [exceptions.md](exceptions.md#public-services) (no Cloudflare Access).
- New "both" service → all of the above, same container/port for DockFlare and Traefik.
- **`include:` is the only source of truth for what runs.** It must match production exactly:
  - A service that moved hosts or was decommissioned has its line **removed**, not commented out. History belongs in git, and `include:` is the only statement of what a host actually runs.
  - A commented line is allowed only for a real standby with a concrete, documented reason to reactivate.
  - A fragment with no line in any `include:` is legacy or under evaluation. It gets no `pihole-dns.yaml` entry until it has an `include:` line, and compliance checks (Watchtower labels, limits, `TZ`, backup, DNS, monitoring) run only on included fragments.

## Mandatory conventions

**Resource limits**, on every service:

```yaml
cpus: 0.50
mem_limit: 256m
pids_limit: 64
```

Raise them only with a documented reason in a comment (e.g. Wolf's `pids_limit`, which counts GStreamer threads).

**Volumes**: bind mounts under `/opt/apps/<name>/`. Never named volumes.

**PUID/PGID**: linuxserver.io images do not default to UID 1000; without explicit values the internal user keeps the image's baked-in UID (911), and writes to a CIFS or fixed-UID bind mount fail with `Permission denied`. Always set `PUID=1000`/`PGID=1000` for these images when they write to such mounts.

**Network**: never a `networks:` definition block in a service yaml. Only reference:

```yaml
networks:
  - cloudflare-net
```

The few exceptions are listed in [Network exceptions](exceptions.md#network-exceptions).

**Timezone**: every service sets `TZ=${TZ}`, never a hardcoded zone.

**Long `environment:` values**: break them with a double-quoted string, `\` at the end of the line (nothing after it) and an indented continuation:

```yaml
environment:
  - "DATA_SOURCE_NAME=postgresql://${DB_USER}:${DB_PASSWORD}@host1:5432/db1?sslmode=disable,\
    postgresql://${OTHER_USER}:${OTHER_PASSWORD}@host2:5432/db2?sslmode=disable"
```

YAML joins the lines with no extra character (verified with `docker compose config`). Without double quotes the `\` is literal and ends up in the value.

## Service internal port

Needed for Traefik labels, DockFlare labels and Homepage widgets. Find it in this order:

1. `EXPOSE`, `command` or `healthcheck` in the service's own yaml.
2. The image's official documentation (Docker Hub, project GitHub).
3. If neither states it, confirm it on a running container (listening sockets) before writing labels. Never guess.
