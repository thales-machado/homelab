# Backlog

Open items that are not conventions and not quirks: things known to be wrong or
unfinished, with enough context to pick them up cold. Delete an entry when it is
done; delete this file when it is empty.

## Wolf image pins are behind (2026-11-01)

`wolf-image-check` has been down since 2026-11-01, which is the check doing its
job: at least one of the four pinned digests (`wolf`, `wolf-ui`, `retroarch`,
`es-de`) moved on GHCR, and `es-de` is roughly six months old. `DRY_RUN=1 sh
scripts/monitoring/check-wolf-image-updates.sh` lists exactly which, without
touching Healthchecks. Bumping them needs a real stream test, so it is a session
of its own, and the reply to upstream issue #576 waits for it.

## Dead duplicates in zangetsu's ~/.bashrc (2026-11-19)

`hlab`, `homelab-cp` and `tf` are now versioned in
`scripts/shell/homelab-functions.sh`, which `~/.bashrc` sources at the end, so
the versioned definitions win. The older copies above that line still exist and
are inert. They are worth removing: a drifted duplicate that silently loses to
the one below it is exactly what cost half a day on 2026-11-19, when a fix was
applied to the copy that never runs.

## Uptime Kuma: empty groups are pruned by hand (2026-11-19)

`setup-uptime-kuma.py` skips anything of type `group`, so a group never gets
deleted by mistake. The cost showed up when the two lab monitors left and
`Lab K8s` stayed behind with zero children, reporting `Child inaccessible`
until it was removed by hand. The criterion for automating it is safe and was
measured that day: of the fourteen groups, only the lab's had zero children,
every other one had between one and sixteen.

## Uptime Kuma: every deploy registers a down event (2026-11-19)

Recreating Traefik, Grafana, Loki or Dagu makes their monitors go down and
alert. Measured rather than assumed: those monitors already run `maxretries 3`
with `retry_interval 20`, so Uptime Kuma waits a full minute, and Traefik was
still out for ninety seconds during the deploy on the night of 11-18. Now that
every push deploys both hosts, this gets more frequent.

So it is a trade-off, not a misconfiguration. Absorbing a deploy needs five or
six retries, which delays a real outage alert from one minute to two. The
alternative is an automatic maintenance window around a deploy: it delays
nothing and costs real work. Decide with these numbers, not by impression.

## Uptime Kuma: 1.x recomputes uptime from the raw table (2026-11-19)

1.x has no aggregate tables, so every monitor-list emit runs one aggregate per
monitor over the whole `heartbeat` table. At 6.6M rows in a 963 MB file that
stopped finishing inside the socket timeout and took the dashboard down with
it. Retention was cut to 30 days and the database shrank to 296 KB, which
contains the problem rather than curing it.

2.x adds `stat_minutely`, `stat_hourly` and `stat_daily` for exactly this. It
is a major upgrade with a schema migration, so it needs its own plan, and
Watchtower will not do it on its own: upstream still points `:latest` at the
1.x line.

## Commit f284b56 has a placeholder subject

It landed on `main` as `Generating commit message...`, the IDE's temporary text.
Fixing it means rewriting published history, which this repo deliberately does
not do. Left as is unless the public history matters more than the rule.

## Alert review, after the first application (2026-11-23)

Agreed while building `seireitei`: review every alert once something real runs
on it. Three items came out of the build itself and have nowhere else to live.

**Pi-hole HA now hides a dead Pi-hole.** The keepalived track script moves the
VIP in about 15 seconds, so a failed Pi-hole stops being visible at all until
the second one also dies. A Grafana rule over the log Alloy already collects
closes it: `{container="keepalived"} |= "Entering FAULT STATE"`. Few lines, and
it reuses the contact point that already exists.

**Control-plane restarts are not watched.** `kube-apiserver-urahara` reached 14
restarts in the first 12 seconds after `kubeadm init`, while etcd was still
coming up, and then stayed at 14. Benign on that day, but PM-0010 was exactly a
control plane in a restart loop and nothing was looking. The lab had
`k8s-lab-control-plane-restart`; `seireitei` has no equivalent yet.

**Do not probe a LoadBalancer address with ICMP.** Cilium answers ARP for
`.241`-`.246` and forwards only the ports the Service declares, so `ping` fails
by design. Confirmed in production on 2026-11-23: HTTP 200 and 100% packet loss
at the same instant. An Uptime Kuma ping check against a cluster service would
be a permanent false alert.

## cfgate is not monitored yet (2026-11-23)

The service checklist was deliberately deferred, not skipped: cfgate is alpha
and may be removed, so the Uptime Kuma entry and the scrape job wait until the
canary has held for a few days. Writing it down because this is exactly the gap
the checklist exists to prevent.

Three pieces when it stays: the controller's metrics on 8080 in `cfgate-system`
need a NodePort Service to be reachable from the VictoriaMetrics in Docker, the
same way `kube-state-metrics` is exposed on 30808; a `job_name` in
`prometheus.yml`; and two monitors in `setup-uptime-kuma.py`, one on
`cfgate.thalesmachado.net` with a keyword check for `canary ok` and one on
whatever real hostname the tunnel serves, because a single check cannot tell
the tunnel and the app apart. The connector's own listener (44483) carries metrics, probes and
diagnostics together, and its readiness does not establish origin reachability,
so it is not a substitute for an end-to-end check.

Alert on the `CloudflareDNS` status fields rather than on its `Ready` condition:
`status.failedRecords`, `status.pendingRecords` and `status.pendingWrites`
(alongside `status.syncedRecords` and the per-record `status.records[].status`).
A single hostname can fail to write while the resource as a whole still reports
`Ready=True`, which is the failure a `Ready` check would miss. `status.records`
is also the one place that lists every hostname cfgate owns, useful when
answering what it would delete.

## No deploy has run since 99a740f (2026-11-23) - RESOLVED same day

Found while moving the site off zangetsu: `/opt/homelab` there was three
commits behind, and the containers had been created from that stale clone. The
Komodo webhook fires from `ci.yaml` after `[yaml, compose, shell, python]`, and
`inventory`/`terraform` do not gate it, so either one of those four jobs is red
or the `curl -f` to the webhook is failing - which the Komodo doc describes as
exit 22 on a `KOMODO_HOMELAB_<HOST>_WEBHOOK_SECRET` mismatch, silent until
someone opens the run. Not diagnosed yet: open the Actions run for `bc156f8`
and look at which job is red. This affects every future commit on both hosts,
not just the site.

Root cause, found the same evening: not the webhook at all. Core logs show it
arriving and authenticating for both stacks all day. Periphery was pinned at
127 of its 128 `pids_limit` and could not spawn a thread, so every deploy died
without an error anywhere. Raised to 1024 (Core to 512) and recreated by hand
on both hosts. The lesson is in docs/services/komodo/README.md.

Recovery used on zangetsu, straight from `docs/services/komodo/README.md`: `sudo chown -R
keydrop:keydrop /opt/homelab`, then `git fetch && git reset --hard
origin/main`. Periphery writes as root, so the ownership drifts back on the
next deploy; that is expected, not a fix to repeat preemptively.

## The OpenSpeedTest page never finishes loading (2026-11-24)

Pre-existing, not caused by the move to the cluster: the same page was already
spinning while the service ran in Docker behind Traefik. Server and network are
both ruled out. Against the pod directly and through the Gateway, `/`,
`/downloading` (30 MB) and `/upload` (10 MB) all answer 200, the last in 8 ms.
The header and footer render and the middle spins, which is the app's own
JavaScript failing to initialise.

That leaves the browser or something the page fetches and cannot reach - a
likely candidate in this network is an external resource Pi-hole blocks, with
the script waiting on it. The next step is one look at the Network tab while
reloading, to see which request hangs. The container also logs
`crond: Operation not permitted` under the dropped capabilities, which looks
unrelated but has not been ruled out.

## Nothing watches the cluster's addon versions (2026-11-25)

`renovate.json` sets `"enabledManagers": ["docker-compose"]` with a file pattern
restricted to `docker/services/`, so Renovate never looks at `k8s/`. Watchtower
only covers containers on the two hosts. The result is that Docker images are
watched twice and the cluster by nothing.

Four charts are pinned in `k8s/argocd/applications/` with no trigger at all:
cert-manager `v1.21.3`, cfgate `1.10.0`, Gateway API CRDs `v1.6.3` and
kube-state-metrics `9.1.0`. cert-manager is the one that issues the certificates.

Renovate's built-in `argocd` manager reads `targetRevision` in Application
manifests and checks `repoURL` for newer chart versions, covering the helm,
docker and git-tags datasources, which takes all four of the above. The trap:
that manager has no default file patterns, because there is no common filename
convention for Argo CD YAML, so enabling it without setting
`managerFilePatterns` silently does nothing. The `kubernetes` manager covers the
image tags under `k8s/apps/`.

Outside any trigger as well: Cilium, Argo CD itself, the CoreDNS configmap and
kubeadm are applied by hand. That is correct for bootstrap, since the CNI has to
exist before Argo can run, but it means those four only move when somebody
remembers. They belong in a runbook with the version written down.

## Review alert coverage (2026-12-03)

Two outages stayed red in Uptime Kuma for over a day with no WhatsApp alert: the
seireitei tunnel ([2026-12-02](incidents/2026-12-02-cilium-mtu-broke-tunnel-quic.md))
and Paperless by IP ([2026-11-26](incidents/2026-11-26-paperless-rejected-ip-host.md)).
Review every alert: what is not covered, what is covered but never delivered.

- Uptime Kuma: `resend_interval` is 0 (checked on three monitors), so a failure
  notifies once, on the state change. Thales received no warning: check that the
  first notification reaches WhatsApp (webhook to the `Homelab Notify` workflow).
- VictoriaMetrics and Grafana rules, Healthchecks, Dagu failures and the n8n
  error workflow: list what each one covers and where it ends.
- An end-to-end test: break something on purpose and confirm the message arrives.

## Samba keeps a dead Google Drive mount when rclone is recreated (2026-12-03)

On urahara, `samba` binds `/mnt/remote/Media` (rslave) and `rclone` mounts the
Drive on `/mnt/remote`. Recreating rclone leaves samba on the old FUSE mount:
`ls /shares/media` answers `Socket not connected` while the healthcheck still
says healthy, and only a restart of samba recovers it. It happened on the deploy
of `b8b10ab`, and any rclone update (Watchtower included) can do the same.

Bind `/mnt/remote` whole instead of the subfolder, with rslave propagation. Test
it by recreating rclone: if the bind lands on the FUSE mount itself, the new
mount may not propagate and the parent directory has to be bound instead. The
healthcheck should also read the share.

## Cloudflare config made by hand is not in Terraform (2026-12-04)

`terraform/cloudflare` manages only part of the account. Everything created in
the dashboard (DNS records, redirects, Access apps and policies, tunnels, API
tokens, Worker routes) should be imported with `import` blocks and kept there,
so a change shows up in `tf cloudflare plan` instead of only in the dashboard.
Start by listing what exists per zone (`thalespm.me` first) and per account,
then import subject by subject following `docs/operations/terraform.md`.
The WAF custom rules are done (`terraform/cloudflare/waf.tf`, 2026-12-06).

`CF_API_TOKEN` (`homelab-cloudflared`, id `27f9a14c25d78dd72b65602e6975a50d`)
is the single homelab token by decision (docs/conventions/env.md); importing a
new resource type may need one more permission on it.

## Pi-hole sync can run before the host has the new file (2026-12-04)

`sync-pihole-dns.yaml` fires the n8n webhook on the same push that deploys the
hosts, and `sync-pihole-dns.sh` reads `pihole-dns.yaml` from `/opt/homelab` on
zangetsu. Nothing orders the two: on 40b3a3d the workflow succeeded in 9 s,
before the checkout on zangetsu had the commit, and `bao.lan.thalespm.me` stayed
missing until the script was run again by hand. Every new record has this race
and the workflow reports green. The fix is an ordering guarantee, not a retry:
either the sync reads the file at the pushed SHA (passed in the webhook payload
and checked against `git rev-parse HEAD` on the host, failing if they differ),
or the sync job moves into `ci.yaml` after the zangetsu deploy and waits for
the host's HEAD to reach the SHA before triggering.

Happened again on 2026-12-07 (n8n.thalespm.me) and 2026-12-08
(auth.thalespm.me). A second problem showed up with split-horizon names: after
the record was applied, Pi-hole kept serving the public answer it had cached
from an earlier query, until `pihole reloaddns` on both instances. The sync
should end with a cache flush (`reloaddns`) on each Pi-hole it changed.

## Several databases share one credential, DB_USER/DB_PASSWORD (2026-12-05)

immich and tandoor on urahara and komodo (FerretDB's Postgres) on zangetsu
use the same Postgres user and password, kept in OpenBao as
`homelab` `kv/shared/db`. A leak of one is a leak of all, and per-path policies
in OpenBao cannot separate them. paperless-ngx and evolution-api already have
their own (`kv/hosts/urahara/<service>`). Give each database its own user and
password: `ALTER USER` in that Postgres, the new value under
`kv/hosts/<host>/<service>`, its template reading it, then a coordinated
restart of the app and its database. Production data: one service at a time,
with a backup first.

Tandoor done 2026-12-07: same role `homelab`, its own password in
`kv/hosts/urahara/tandoor-db` (read by tandoor, postgres-backup and
postgres-exporter; zangetsu's policy reads only that path), `ALTER ROLE` then
`docker compose up -d tandoor-db tandoor`. Immich the same way, same day
(`kv/hosts/urahara/immich-db`). Left: komodo (Komodo is human-only).

## Shared secrets that the segregation rule forbids (2026-12-05)

`docs/conventions/env.md` ("Secrets in OpenBao") allows `kv/shared/*` only for
the admin login and single-issue service credentials. These came from the old
`.env` and break it; each needs a credential per consumer, issued at the
provider, then the old one revoked:

- `kv/shared/db`: see the entry above (komodo).

## Homepage widget credentials still over-privileged (2026-12-07)

Plan item 08, item 4 (per-consumer credentials). Done: Komodo (service user
`homelab`, group `readonly`), Docker Hub (one token per host), Paperless (user
`homepage`, view-only, token), Grafana and qBittorrent widgets removed. Paused
by Thales until each case is surveyed (what the widget really calls, what
exists today, the best setup):

- **Immich**: done 2026-12-07, Homepage uses `homepage-ro`
  (`server.statistics`); `albums` is kept in the password manager for
  `scripts/immich/immich-create-albums-from-folders.py`. Left: delete the old
  key "homepage" (`all`) in Immich and `IMMICH_API_KEY` from the zangetsu `.env`.
- **QNAP**: Homepage logs in with the same user that mounts the CIFS shares
  (`scripts/setup/setup-nas-mounts.sh`), with write access. Needs a user that
  only reads system status, and a check of what the qnap widget calls. The
  template must then render it under another name (`QNAP_READ_USER`...): the
  host `.env` keeps `QNAP_USER`/`QNAP_PASSWORD` for the mounts, and a `.env`
  key overrides the `env/` file (as `IMMICH_READ_API_KEY` and
  `HEALTHCHECKS_READ_API_KEY` do for Homepage).
- **UniFi**: Homepage and unpoller both use the local admin `unpoller`
  (`kv/hosts/zangetsu/homepage` and `kv/hosts/zangetsu/unpoller`). One View
  Only admin each; confirm unpoller works with View Only.
- **Healthchecks**: Homepage uses the project's read-only key since
  2026-12-07 (a project has one read-write and one read-only key, no more).
  `scripts/monitoring/healthchecks-textfile.sh` uses it too, from
  `kv/hosts/zangetsu/healthchecks-read`; the read-write `HEALTHCHECKS_API_KEY`
  stays in the `.env` for `tf healthchecks` and `check-wolf-image-updates.sh`.
- Leftover: fields `grafana_user`/`grafana_password` in
  `kv/hosts/zangetsu/homepage` and the Grafana user `homepage`, unused since
  the Grafana widget was removed.

## Rotate database credentials through OpenBao (2026-12-05, approved by Thales)

Database passwords came from `.env` and never change. The tool is OpenBao's
database secrets engine (in the `homelab` namespace), in this order:

1. **Prerequisite:** one Postgres user per service (entry "Several databases
   share one credential" above). Rotating a shared user breaks every service
   on it.
2. **Apps (immich, paperless-ngx, tandoor, evolution-api, komodo):** static
   roles with a long `rotation_period` (30 to 90 days), the agent re-rendering
   `env/<service>.env` and a coordinated restart of the app, tried on one
   service first. Not 24 h: these apps read the password only at start and keep
   a connection pool, so every rotation is a restart, and an agent that restarts
   containers needs the Docker socket (root on the host).
3. **Short-lived dynamic credentials (TTL 1 h or less)** where the consumer asks
   per use: the operations agent of plan item 10 and a human read-only session
   on a database. Nobody keeps a database password and every access is audited.

OpenBao runs in seireitei and must reach each Postgres: decide per database
whether to publish its port to the cluster's node address only, and add it to
the Cilium egress policy of the `openbao` namespace.

## Traefik's cross-host.yml is not applied by the deploy (2026-12-08)

`cross-host.yml` reaches Traefik only through
`scripts/setup/setup-traefik-config.sh`, run by hand; a push that changes it
deploys nothing (incident 2026-12-08, n8n). A single-file bind mount from the
repo would not work either (git replaces the file, the mount keeps the old
inode). Options: mount the repo's `dynamic/` directory and render
`middlewares.yml` (which carries the CrowdSec key) through bao-agent into a
second directory Traefik also watches, or run the script from a Komodo
post-deploy hook.

## Stateful apps auto-updated by Watchtower on floating tags (2026-12-25)

On 2026-12-22 Watchtower moved Immich from v3 to v4 (`:release`), a major with
database migrations, and Immich was down for 13h
(`docs/incidents/2026-12-22-immich-v4-via-watchtower.md`). Immich is now pinned
and out of Watchtower; these still carry the Watchtower label on a floating tag
and keep data under `/opt/apps`: Vaultwarden, Paperless-ngx, Uptime Kuma (a
2.x major will migrate its database), Grafana, Loki, VictoriaMetrics, Dagu,
Pi-hole, Home Assistant (`:stable`), Healthchecks, CrowdSec, Homepage,
qBittorrent, Stirling-PDF, Scrutiny, DockFlare, Tailscale. Decide per app: pin a
version and update by hand (runbook with the steps, as `docs/services/immich/`),
or keep Watchtower on a tag that cannot cross a major. Stateless ones (Dozzle,
exporters, Alloy) can stay as they are.

## urahara does not power on after a power outage (2026-12-30)

After the outage of 2026-12-27 urahara stayed off for three days, until Thales
powered it on (docs/incidents/2026-12-30-power-outage-recovery.md). zangetsu
and the NAS came back alone. Check the GMKtec K8 BIOS for "restore on AC power
loss" / "power on after power failure" and set it to on; the same for the USB
case of the 4 TB games disk, which also stayed off.

## The 4 TB USB games disk can keep all of urahara's Docker down (2026-12-30)

`docker.service.d/nas-mounts.conf` has `/mnt/games-4tb` in
`RequiresMountsFor=`. If the USB case is off at boot, that mount fails and
Docker does not start, so Immich, Paperless and everything else on urahara
stays down for a disk only Wolf uses. Decide whether only Wolf should depend
on it (for example a `wolf` that refuses to start without the mount) instead of
all of Docker.

## CrowdSec LAPI on urahara is a single point of failure for zangetsu's routes (2026-12-30)

The bouncer runs in `crowdsecMode: live` against the LAPI at
`192.168.15.215:8082`. With the LAPI unreachable it answers 403 to every
request (seen in an offline test of the vendored plugin), so urahara down
means every `crowdsec@file` route on zangetsu, `auth.thalespm.me` included,
blocked. Options to weigh: `stream` mode (keeps the last decision list in
memory, `updateMaxFailure` controls when it gives up), or the LAPI on zangetsu.
