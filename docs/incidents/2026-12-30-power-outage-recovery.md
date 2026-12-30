# Power outage: urahara stayed down, then every LAN route answered 404

## Summary

A power outage on 2026-12-27 (around 21:27 UTC) turned off urahara and the USB
case of the 4 TB games disk. zangetsu and the NAS came back on their own.
urahara stayed off until Thales powered it on, on 2026-12-30 around 11:10 UTC.
It took two more boots for its apps to come up, and after that Immich (on the
phone, at home), Wolf (TV) and every other `*.lan.thalespm.me` route still
failed until Traefik was restarted at 11:41 UTC. No data was lost.

## Root cause

Three separate failures, each one hiding the next.

1. **urahara did not power on by itself** after the power came back: its BIOS
   had `Advanced > Auto Power On = Power Off`, so it waited for a human.
2. **The NAS mounts ran before the link was up.** The CIFS `.mount` units were
   ordered only `After=network-online.target`, which this host reaches before
   the RTL8125B 2.5GbE link negotiates (the same reason
   `docker-network-delay.service` exists). Each mount failed with
   `mount error(101): Network is unreachable`, and `docker.service`, which has
   `RequiresMountsFor=` on them, failed with `result 'dependency'` and never
   retried. This is the cause of the backlog item "CIFS mounts fail on the
   first attempt at boot" (2026-11-19).
3. **Traefik booted without its CrowdSec plugin.** zangetsu's Traefik
   downloads `crowdsec-bouncer` from `plugins.traefik.io` on every start, even
   with the archive already in `/plugins-storage`. At 08:18 local the download
   failed (no outbound network yet), Traefik logged
   `unable to set up plugins environment` and started anyway with the plugin
   disabled. `crowdsec@file` did not exist, so every router that references it
   (almost all of them, including `auth.thalespm.me` on the LAN) was dropped
   and answered `404 page not found`. Knock-on effects: Immich login at home
   goes through `auth.thalespm.me`, Wolf's route was dropped, and
   `stirling-pdf` restarted in a loop because its OIDC discovery URL returned
   404.

Not related: Authentik itself, the Authentik rollout of the previous days,
and SSH. SSH from WSL failed because WSL had lost its NAT to the LAN after the
PC rebooted. SSH from Windows to both hosts worked the whole time.

## Fix

- Traefik loads the plugin locally (`experimental.localPlugins`) from
  `docker/services/platform/networking/traefik/plugins-local/`, vendored at
  v1.7.1, so starting it no longer needs internet
  (`docs/architecture/ingress.md`, "CrowdSec plugin").
- The four CIFS mounts on urahara are ordered after
  `docker-network-delay.service`, which waits until the gateway answers.
- urahara BIOS (NucBox K8 1.07): `Auto Power On` set to `Power On` on
  2026-12-30. Every other setting was reviewed and kept. GMKtec publishes no
  newer BIOS for the K8, and none is needed.
- The next boot (same day, after the BIOS change) waited 26 s for the link,
  then mounted the NAS on the first try and started Docker with no manual step.
- The 4 TB games disk's USB case cannot power on by itself, and
  `/mnt/games-4tb` was in Docker's `RequiresMountsFor=`: unplugging the case on
  2026-12-30 09:23 local stopped all of Docker on urahara. The disk left that
  list, and its bare mount point is immutable, so without it only Wolf, Samba
  and qBittorrent fail.
- The CrowdSec bouncer moved from `live` to `stream` mode with
  `updateMaxFailure: -1`, so the LAPI on urahara being down no longer blocks
  every route on zangetsu (found while testing the vendored plugin offline).
- Recovery on the day: Thales rebooted urahara (mounts and Docker came up on
  that boot), then `docker restart traefik` on zangetsu loaded the plugin.

## Lesson

Anything a host needs to start its routes or its apps must be on the host or
in the repo: never downloaded at boot, and never behind a target that the
host is known to reach too early.
