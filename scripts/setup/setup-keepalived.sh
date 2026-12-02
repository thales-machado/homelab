#!/bin/bash
# Renders the keepalived config (Pi-hole HA VIP) for the container.
#   Source config is versioned in scripts/setup/keepalived/keepalived-<host>.conf
#   with a __VRRP_PASS__ placeholder; never commit the real password. This
#   script replaces the placeholder with the .env value and writes the result
#   to /opt/apps/keepalived/keepalived.conf, and copies the Pi-hole track
#   script next to it, both of which the container
#   (network_mode: host, docker/services/platform/networking/keepalived/keepalived.yaml)
#   mounts read-only.
# Rerun whenever the VRRP password or the versioned config changes, then run
# `docker compose up -d --force-recreate keepalived` (single-file bind mount:
# the container does not see the new content until it is recreated).
set -euo pipefail

# Overridable for scripts/tests/; the defaults are production.
REPO_DIR="${REPO_DIR:-/opt/homelab}"
APPS_DIR="${APPS_DIR:-/opt/apps}"
ETC_ENVIRONMENT="${ETC_ENVIRONMENT:-/etc/environment}"
# sudo does not inherit /etc/environment (PAM only loads it for login shells),
# and this script needs root to write /opt/apps, so read it back when unset.
ENV_FILE="${HOMELAB_ENV:-}"
if [ -z "$ENV_FILE" ] && [ -r "$ETC_ENVIRONMENT" ]; then
  ENV_FILE=$(grep -E '^HOMELAB_ENV=' "$ETC_ENVIRONMENT" | tail -1 | cut -d= -f2- | tr -d '"')
fi
: "${ENV_FILE:?HOMELAB_ENV is not set and not present in /etc/environment}"
# the OS hostname can differ from the name used in the repo (e.g. zangetsu
# is "lemon-pi5" in the OS), so derive it from the HOMELAB_ENV path
# (hosts/<name>/.env, the real source of truth) instead of `hostname -s`
HOSTNAME_SHORT="$(basename "$(dirname "$ENV_FILE")")"

CONF_SRC="$REPO_DIR/scripts/setup/keepalived/keepalived-${HOSTNAME_SHORT}.conf"
if [ ! -f "$CONF_SRC" ]; then
  echo "Error: no versioned config for this host (${HOSTNAME_SHORT})."
  echo "Expected: $CONF_SRC"
  exit 1
fi

VRRP_PASS=$(grep -m1 '^KEEPALIVED_VRRP_PASS=' "$ENV_FILE" | cut -d'=' -f2- || true)
if [ -z "$VRRP_PASS" ]; then
  echo "Error: KEEPALIVED_VRRP_PASS not found in .env (must match on both hosts)"
  exit 1
fi
# VRRP PASS authentication uses only the first 8 characters: keepalived
# truncates a longer auth_pass itself, so rendering the first 8 keeps the
# same effective password on both nodes and makes the limit visible.
if [ "${#VRRP_PASS}" -gt 8 ]; then
  echo "Warning: KEEPALIVED_VRRP_PASS has ${#VRRP_PASS} characters; VRRP uses only the first 8"
  VRRP_PASS="${VRRP_PASS:0:8}"
fi
# keepalived.conf treats whitespace, '#', '!' and '"' as syntax.
if ! [[ "$VRRP_PASS" =~ ^[^[:space:]\#\!\"]+$ ]]; then
  echo "Error: KEEPALIVED_VRRP_PASS must not contain whitespace, '#', '!' or '\"' in its first 8 characters"
  exit 1
fi
if [ "$(grep -c '__VRRP_PASS__' "$CONF_SRC")" -ne 1 ]; then
  echo "Error: $CONF_SRC must contain __VRRP_PASS__ exactly once"
  exit 1
fi

CHECK_SRC="$REPO_DIR/scripts/networking/keepalived-check-pihole.sh"
if [ ! -f "$CHECK_SRC" ]; then
  echo "Error: track script not found: $CHECK_SRC"
  exit 1
fi

mkdir -p "$APPS_DIR/keepalived"
# Bash replacement, not sed: '/', '&' and '\' in the password are literal here.
# The quotes around the replacement keep bash 5.2's patsub_replacement off it.
conf=$(<"$CONF_SRC")
(umask 077; printf '%s\n' "${conf//__VRRP_PASS__/"$VRRP_PASS"}" > "$APPS_DIR/keepalived/keepalived.conf")
chmod 600 "$APPS_DIR/keepalived/keepalived.conf"
echo "✓ config rendered to $APPS_DIR/keepalived/keepalived.conf"

# Docker creates a directory when a single-file bind mount source is missing,
# which happens if the container is recreated before this script ever ran.
if [ -d "$APPS_DIR/keepalived/check-pihole.sh" ]; then
  rm -rf "$APPS_DIR/keepalived/check-pihole.sh"
fi
install -m 0755 "$CHECK_SRC" "$APPS_DIR/keepalived/check-pihole.sh"
echo "✓ track script installed to $APPS_DIR/keepalived/check-pihole.sh"

echo "OK - now start/recreate the container:"
echo "  docker compose up -d --force-recreate keepalived"
echo "  docker logs keepalived --tail 30"
echo "  ip -o -4 addr show | grep 192.168.15.248   # should only show up on the MASTER host (zangetsu)"
echo "  docker logs keepalived 2>&1 | grep chk_pihole   # track script must report succeeded, not failed"
