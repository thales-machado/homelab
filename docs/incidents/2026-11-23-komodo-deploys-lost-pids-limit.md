# Deploys silently lost: Komodo Periphery at its `pids_limit`

## Summary

Three commits never reached the hosts. The webhook arrived, Core logged `Successfully authenticated incoming webhook`, and the deploy never happened, with no error anywhere.

## Root cause

Periphery collects stats from every container every 30 seconds and runs `docker compose` over the whole stack on deploy, so its thread use grows with the number of containers. At the usual 128 it sat at 127/128 on a 37-container host and could not spawn a thread (`pthread_create failed: Resource temporarily unavailable`; `docker exec` failed with `unable to spawn stage-1`). Core was at 127/128 too.

## Fix

`pids_limit` raised to 1024 on Periphery and 512 on Core, recreated by hand on both hosts.

## Rule it produced

`pids_limit` on an agent scales with the host, not with the service. Check with `docker stats --no-stream --format '{{.Name}} {{.PIDs}}'`. See [komodo](../services/komodo/README.md).
