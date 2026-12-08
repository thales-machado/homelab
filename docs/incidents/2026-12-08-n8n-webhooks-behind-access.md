# n8n webhooks fell behind Cloudflare Access while making the editor LAN only

## Summary

From about 2026-12-08 00:40 to 00:44 UTC, every public call to
`n8n.thalespm.me/webhook/...` got a 302 to the Cloudflare Access login instead
of reaching n8n: Stone/PIX, the GitHub "Sync Pi-hole DNS" workflow (its rerun
failed with 302) and any other external webhook. After the fix, from 00:44
until the old tunnel rule was force-deleted, the n8n editor was reachable from
the internet behind n8n's own login only.

## Root cause

Commit 56083f5 made the editor LAN only (plan item 09): it removed the
whole-host DockFlare rule (`dockflare.hostname`, Access group `homelab-admin`)
and dropped `access.group: public-default-bypass` from the two webhook path
rules. DockFlare applies the two kinds of change on different clocks:

- the path rules' Access apps (the bypasses) were deleted at once;
- the whole-host rule and its Access app are only removed after
  `GRACE_PERIOD_SECONDS` (28800 s, 8 h), as for a stopped container.

During that window the whole-host Access app covered every path, webhooks
included, with no bypass left.

## Fix

The whole-host Access app (`n8n.thalespm.me`) was deleted through the
Cloudflare API (Thales's OK), which brought the webhooks back. The whole-host
rule, still in its grace period and now without Access, was force-deleted in
DockFlare, which removed it from DockFlare's state but left the ingress entry
in the remote config of urahara's tunnel (an agent tunnel): the editor kept
answering from the internet. A restart of the DockFlare controller did not
push the config either. The entry was removed through the Cloudflare API
(`cfd_tunnel/<id>/configurations`, version 24, the previous config saved
first), at about 01:00 UTC.

The same commit's `cross-host.yml` change (Traefik router for
`n8n.thalespm.me`) had not reached Traefik either: that file is copied to
`/opt/apps/traefik/dynamic/` by `scripts/setup/setup-traefik-config.sh`, which
no deploy runs. It was run by hand (hot reload, no restart).

## Rule it produced

- Removing Cloudflare Access from a host that keeps public paths: keep the
  paths' `access.group: public-default-bypass` until the host's own Access app
  is gone, then remove the bypass in a later change. Or delete the whole-host
  rule first (DockFlare's force delete) and only then touch the paths.
- After removing a DockFlare rule, check the tunnel's remote config
  (`cfd_tunnel/<id>/configurations`), not only DockFlare's UI: with agent
  tunnels the ingress entry can stay behind.
- A change to `cross-host.yml` needs `setup-traefik-config.sh` on zangetsu
  after the deploy (`docs/conventions/cross-host.md`).
