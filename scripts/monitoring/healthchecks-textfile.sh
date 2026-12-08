#!/bin/sh
# Publishes the state of every Healthchecks check as node-exporter textfile
# metrics, so "the backup job did not run" becomes a Grafana alert on the same
# path that already reaches a phone.
#
# Why this exists: Healthchecks notifies on the transition into down and never
# again. A check that stays red sends one message and goes quiet. postgres-backup
# sat red for 71 days that way, and sqlite-backup-urahara for 7, each after a
# single notification nobody saw twice.
#
# Why not the Prometheus endpoint Healthchecks ships: it carries the project key
# in the URL path, which cannot live in a public repo, and it reports nothing
# when Healthchecks itself is wedged. Here the key travels in a header, and
# node_textfile_mtime_seconds plus hc_scrape_timestamp_seconds expose this
# script dying, which a textfile metric would otherwise hide by serving its last
# value forever.
#
# Run by a systemd timer, not a Dagu DAG, so it survives Dagu being the thing
# that broke. See hosts/zangetsu/rootfs/etc/systemd/system/healthchecks-textfile.timer.
set -eu

OUT_DIR=/var/lib/node-exporter/textfile
OUT="$OUT_DIR/healthchecks.prom"
API="${HEALTHCHECKS_API:-http://192.168.15.214:8000}"

: "${HOMELAB_ENV:?HOMELAB_ENV is unset (the unit needs EnvironmentFile=/etc/environment)}"
# The project's read-only key, rendered by bao-agent next to the .env
# (hosts/zangetsu/bao-agent/templates/ops-healthchecks.env.ctmpl). The file
# stays on disk, so this keeps working while OpenBao or the agent is down.
KEYF="$(dirname "$HOMELAB_ENV")/env/ops-healthchecks.env"
KEY=$(grep '^HEALTHCHECKS_READ_API_KEY=' "$KEYF" | cut -d= -f2-)
[ -n "$KEY" ] || { echo "HEALTHCHECKS_READ_API_KEY is empty in $KEYF" >&2; exit 1; }

mkdir -p "$OUT_DIR"

# curl -f would exit silently on any non-2xx and hand empty input to python,
# which then dies on a JSON error that says nothing about the real cause.
RAW="$OUT_DIR/.healthchecks.json"
CODE=$(curl -sS --max-time 20 -o "$RAW" -w '%{http_code}' \
  -H "X-Api-Key: $KEY" "$API/api/v3/checks/") || {
  echo "cannot reach $API" >&2
  exit 1
}
if [ "$CODE" != "200" ]; then
  echo "Healthchecks answered HTTP $CODE:" >&2
  head -c 300 "$RAW" >&2
  exit 1
fi

# Written to a temporary file and renamed: node-exporter reads this file on its
# own schedule and must never see it half written.
python3 -c '
import json, sys, time

data = json.load(sys.stdin)
checks = data.get("checks", [])
if not checks:
    sys.exit("Healthchecks returned no checks")

lines = [
    "# HELP hc_check_up 1 unless the check is in the down state.",
    "# TYPE hc_check_up gauge",
]
for c in checks:
    name = str(c.get("name", "")).replace("\\", "\\\\").replace("\"", "\\\"")
    lines.append("hc_check_up{name=\"%s\"} %d" % (name, 0 if c.get("status") == "down" else 1))

lines += [
    "# HELP hc_scrape_timestamp_seconds When this file was last written.",
    "# TYPE hc_scrape_timestamp_seconds gauge",
    "hc_scrape_timestamp_seconds %d" % time.time(),
    "",
]
sys.stdout.write("\n".join(lines))
' < "$RAW" > "$OUT.tmp"

mv "$OUT.tmp" "$OUT"
rm -f "$RAW"
