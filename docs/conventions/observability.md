# Observability

Metrics: VictoriaMetrics (Prometheus-compatible, viewed through Grafana). Logs: Grafana Alloy (River syntax, not YAML) → Loki, 15-day retention.

`postgres-exporter` monitors every Postgres from one container in multi-target mode (`metrics_path: /probe` + `auth_modules`, rendered by bao-agent from `hosts/zangetsu/bao-agent/templates/postgres_exporter.yml.ctmpl`). `DATA_SOURCE_NAME` with comma-separated DSNs is not used: it only reported the first DSN, with no label to tell them apart. A new Postgres gets a new `auth_module` plus a target in `prometheus.yml` (job `postgres-exporter`), never a new exporter container.

**Apps behind Authentik.** A monitor (Kuma or blackbox) of an app protected by Authentik hits the container directly on a health path that needs no login (`/healthcheck`, `/api/health`), never `/` and never the protected hostname: `/` answers 401 or a login redirect (false DOWN), and through forward-auth the hostname lands on the Authentik login page, which is 200 (false UP). Dozzle's monitor on `/` went DOWN on 2026-12-08 when its auth moved to Authentik. `scripts/checks/check-monitor-auth.py` enforces it (CI job `monitors`, a deploy gate, and pre-commit); it reads the protected hosts from `terraform/authentik/*.tf` (`meta_launch_url`, `external_host`). An app in `local.oidc_apps` logs in by itself and is not behind forward-auth, so a health path on its own hostname is allowed there (OpenBao's `/v1/sys/health`); only its `/` is refused. Putting an app behind Authentik means fixing its monitor in the same commit.

**Uptime Kuma runs without NSCD or DNS cache.** The image's NSCD keeps a host for an hour, so a container recreated with a new IP on `cloudflare-net` showed DOWN (`ECONNREFUSED <old IP>`) while it answered: Dozzle on 2026-12-06, Homepage, Healthchecks and Traefik on 2026-12-18. `setup-uptime-kuma.py` turns both settings off on every run (`ensure_no_dns_cache`).

**Mandatory checklist when adding or removing a service** (this prevents silent monitoring gaps; before it existed, an alert stayed dead for months on a removed container and about ten services were never monitored):

1. `scripts/setup/setup-uptime-kuma.py`: add/remove the entry in `MONITORS` (services with HTTP/TCP) **or** `DOCKER_MONITORS` (containers with no HTTP/TCP and no `up` scrape: databases, redis, keepalived, agents; checked through each host's `docker-socket-proxy`, unhealthy counts as DOWN), **then run the script**. It syncs both ways (creates missing monitors, deletes orphans), but only when run. Uptime Kuma's port is not published, so run it in a throwaway container on `cloudflare-net`:
   ```bash
   docker run --rm --network cloudflare-net \
     -v /opt/apps/uptime-kuma:/app/data:ro -v /opt/homelab/scripts/setup:/s:ro \
     -e UK_URL=http://uptime-kuma:3001 -e UK_PASS=... python:3-slim \
     sh -c "pip install -q uptime-kuma-api && python3 /s/setup-uptime-kuma.py"
   ```
   Every monitor needs the `WhatsApp - Homelab Notify` notification. Its "default" flag only applies in the UI, so a monitor created through the API without `notificationIDList` never alerts (20 of 41 monitors were silent). The script reconciles this on every run. **Keep the history bounded.** 1.x has no aggregate tables: it computes uptime from the raw `heartbeat` table on every monitor-list emit, once per monitor. On 2026-11-19 that table held 6.6M rows in a 963 MB file, 82 aggregates per emit, and the event stopped finishing inside the socket timeout: the dashboard rendered empty, every list call from the script timed out and a single `DELETE` took 2.2s. Retention is the lever (90 days at 118k rows/day is what got it there); the raised `cpus`/`mem_limit` only buy page cache. 2.x adds `stat_*` tables and is the structural fix.

   The script reads the monitor list from SQLite because the `uptime-kuma-api` monitor-list event hangs indefinitely; mutations still go through the API, with one exception found on 2026-11-19: `delete_monitor()` validates the id by calling `get_monitors()` itself, so it inherits the hang and times out without deleting anything. The script replaces `api.get_monitors` with the SQLite listing before pruning, which makes the library's own check pass while the delete emit works normally.
2. `docker/services/observability/metrics/victoriametrics/prometheus.yml`: add the scrape job if the service exposes metrics (Postgres: multi-target pattern above).
3. `docker/services/observability/metrics/grafana/provisioning/alerting/rules.yaml`: grep for the old container name before removing a service and fix any rule that depends on it.
4. Critical scheduled jobs (backup, sync) get a Healthchecks check (`terraform/healthchecks/`, see `docs/operations/backup.md`). The check is declared there and nowhere else: a job pings a URL it is handed, it never creates or updates its own check over the API. `check-wolf-image-updates.sh` did exactly that (`unique=["name"]`), so every monthly run silently reverted the schedule and tags Terraform had applied. The `slug` is the one field Terraform cannot manage: the provider reports it as computed, and it does not follow a rename, so `n8n-backup-urahara` kept the slug `vaultwarden-backup` from two names ago. Fix it with a single `POST /api/v3/checks/<uuid>` carrying `{"slug": "..."}`; recreating the check would reset its ping history.
5. Rerun the whole checklist after any large migration (reverse proxy, Docker manager, etc.); those are what historically left the gaps.

An alert summary never contains a double quote. The WhatsApp contact point
builds its JSON payload by hand and interpolates the summary raw, so a quoted
container name makes the payload invalid and the webhook answers `400`. Two
rules carried one for months and never delivered anything. Use `*asterisks*`
for emphasis, which WhatsApp renders as bold.
