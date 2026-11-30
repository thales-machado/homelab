# Mount-failure alert could never fire

## Summary

`notify-mount-failure.sh` called n8n by name (`n8n.lan.thalespm.me`) and curl exited 6 (could not resolve host). The alert for a failed NAS mount could never be delivered.

## Root cause

The script runs on the host at boot, before Pi-hole and Traefik are up, which is the only moment a mount failure happens. Names do not resolve yet.

## Fix

The script uses the direct address `http://192.168.15.215:8097/webhook/homelab-notify`.

## Rule it produced

Anything that runs on the host rather than in a container uses the direct IP:port form. See [n8n](../services/n8n/README.md).
