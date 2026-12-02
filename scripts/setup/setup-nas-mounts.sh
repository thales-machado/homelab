#!/bin/bash
# Provisions the homelab NAS (CIFS) mounts:
#   1. Credentials (/etc/.nas-credentials) from the .env
#   2. Enables the .mount units of this host (installed from
#      hosts/<host>/rootfs/ by hosts/apply.sh, together with the docker.service
#      drop-in that makes Docker wait for them)
# Requires sudo; run manually.
# Run hosts/apply.sh --apply first. Rerun whenever the QNAP password changes.
set -euo pipefail

# Overridable for scripts/tests/; the defaults are production.
REPO_DIR="${REPO_DIR:-/opt/homelab}"
CRED_FILE="${CRED_FILE:-/etc/.nas-credentials}"
SYSTEMD_DIR="${SYSTEMD_DIR:-/etc/systemd/system}"
ENV_FILE="${HOMELAB_ENV:?HOMELAB_ENV is not set}"
HOST_NAME="$(basename "$(dirname "$ENV_FILE")")"

# --- 1. CIFS credentials ---
QNAP_USER=$(grep -m1 '^QNAP_USER=' "$ENV_FILE" | cut -d'=' -f2- || true)
QNAP_PASSWORD=$(grep -m1 '^QNAP_PASSWORD=' "$ENV_FILE" | cut -d'=' -f2- || true)

if [[ -z "$QNAP_USER" || -z "$QNAP_PASSWORD" ]]; then
  echo "Error: QNAP_USER or QNAP_PASSWORD not found in .env"
  exit 1
fi

# printf writes the values as they are: a heredoc inside `bash -c` expanded
# them a second time, so a `$` or backtick in the password changed it.
# umask 077: the file never exists readable by others, not even briefly.
(umask 077; printf 'username=%s\npassword=%s\ndomain=WORKGROUP\n' "$QNAP_USER" "$QNAP_PASSWORD" \
  | sudo tee "$CRED_FILE" >/dev/null)
sudo chmod 600 "$CRED_FILE"
echo "✓ credentials file updated"

# --- 2. enable this host's mounts ---
# Fixed .mount, never automount: with RequiresMountsFor an idle unmount takes
# Docker down. NEVER stop an active, correct .mount: through RequiresMountsFor
# the stop reaches docker.service.
UNITS_SRC="$REPO_DIR/hosts/$HOST_NAME/rootfs/etc/systemd/system"
[ -d "$UNITS_SRC" ] || { echo "Error: no units for host $HOST_NAME in $UNITS_SRC"; exit 1; }

for src in "$UNITS_SRC"/*.mount; do
  where=$(sed -n 's/^Where=//p' "$src")
  unit=$(systemd-escape -p --suffix=mount "$where")
  [ -f "$SYSTEMD_DIR/$unit" ] || { echo "✗ $unit not installed - run: sudo bash hosts/apply.sh --apply"; exit 1; }
  if sudo systemctl enable --now "$unit"; then
    echo "✓ mount active: $where"
  else
    echo "✗ failed to enable mount: $unit - see journalctl -xe"
  fi
done

echo "OK - verify with: findmnt -t cifs,ext4"
