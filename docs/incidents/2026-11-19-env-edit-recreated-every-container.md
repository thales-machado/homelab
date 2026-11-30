# `.env` edit recreated every container on both hosts

## Summary

One `WATCHTOWER_NOTIFICATION_URL` edit in the hosts' `.env`, and the next push recreated every container on both hosts, Pi-hole and the LAN's DNS included. Only the three zangetsu services with no `env_file` (`smartctl-exporter`, `victoriametrics`, `keepalived`) kept their uptime.

## Root cause

`env_file: ${HOMELAB_ENV}` injects the whole `.env` into each service's environment. Changing one variable changes every container's config hash, so the next `docker compose up -d` (a Komodo deploy included) recreates all of them.

## Fix

None needed beyond knowing it: the recreate is correct Compose behaviour.

## Rule it produced

Batch `.env` edits instead of pushing them one at a time. See "Editing a host's `.env`" in [docker/README.md](../../docker/README.md#host-operations).
