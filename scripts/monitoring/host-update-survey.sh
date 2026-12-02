#!/usr/bin/env bash
# Read-only survey of what an OS update would do on this host: the first step of
# docs/operations/host-update.md. Installs nothing.
#   sudo /opt/homelab/scripts/monitoring/host-update-survey.sh --refresh
#   --refresh            apt-get update first (package lists only)
#   --textfile DIR       also write DIR/host_update.prom for node-exporter
# The daily host-update-survey.timer runs both, so Grafana sees every host.
#
# The last line is the summary the operations agent reads. Exit 0 whenever the
# survey ran, BLOCKED included: a blocked host is a finding, and a failed timer
# unit would show up as a blocker of its own on every other check.
#
# Not prometheus-community's apt_info.py: it groups by apt origin, and what
# decides a round here is "restarts Docker", "needs a reboot" and "Kubernetes".
set -euo pipefail

REFRESH=0
TEXTFILE=""
while [ $# -gt 0 ]; do
  case "$1" in
    --refresh) REFRESH=1 ;;
    --textfile) TEXTFILE="${2:?--textfile needs a directory}"; shift ;;
    *) echo "usage: $0 [--refresh] [--textfile DIR]" >&2; exit 2 ;;
  esac
  shift
done

# SURVEY_ROOT, SURVEY_HOST and APPLY_SH exist for scripts/tests/: survey a
# scratch tree as a normal user. Production leaves them unset.
R="${SURVEY_ROOT:-}"
if [ -z "$R" ]; then
  [ "$(id -u)" -eq 0 ] || { echo "run with sudo" >&2; exit 2; }
fi
HOST="${SURVEY_HOST:-$(hostname -s)}"
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
APPLY_SH="${APPLY_SH:-$REPO/hosts/apply.sh}"
STATE="$R/var/lib/host-update"
LISTS_MAX_AGE=$((2 * 86400))
DISK_MAX=90
mkdir -p "$STATE"
now=$(date +%s)

if [ "$REFRESH" -eq 1 ]; then
  apt-get -o DPkg::Lock::Timeout=300 update -qq
  touch "$STATE/apt-refreshed"
fi
refreshed=$(stat -c %Y "$STATE/apt-refreshed" 2>/dev/null || echo 0)

declare -A count=([docker]=0 [reboot]=0 [k8s]=0 [other]=0)
security=0
listing=()
while IFS= read -r line; do
  [[ "$line" == */* ]] || continue
  pkg="${line%%/*}"
  rest="${line#*/}"
  suites="${rest%% *}"
  case "$pkg" in
    kubeadm|kubelet|kubectl|kubernetes-cni|cri-tools) class=k8s ;;
    docker-ce|docker-ce-cli|containerd.io|docker-buildx-plugin|docker-compose-plugin|docker-ce-rootless-extras) class=docker ;;
    linux-image-*|linux-headers-*|raspi-firmware|raspberrypi-*|rpi-eeprom|firmware-*|*-microcode) class=reboot ;;
    *) class=other ;;
  esac
  count[$class]=$((count[$class] + 1))
  tag="$class"
  if [[ ",$suites," == *-security,* ]]; then
    security=$((security + 1))
    tag="$class, security"
  fi
  listing+=("  [$tag] $line")
done < <(LC_ALL=C apt list --upgradable 2>/dev/null)
upgradable=$((count[docker] + count[reboot] + count[other]))

if [ "$security" -gt 0 ]; then
  [ -s "$STATE/security-since" ] || echo "$now" > "$STATE/security-since"
  security_since=$(cat "$STATE/security-since")
else
  rm -f "$STATE/security-since"
  security_since=0
fi

# Held for good, so no apt run outside the runbook can move them: a kubelet
# upgraded outside kubeadm breaks the node, and a new docker-ce or
# containerd.io restarts every container (and, on urahara, every pod).
held=$(apt-mark showhold)
hold_ok=1
unheld=()
for p in kubeadm kubelet kubectl docker-ce containerd.io; do
  if dpkg-query -W -f='${Status}' "$p" 2>/dev/null | grep -q 'install ok installed'; then
    grep -qx "$p" <<<"$held" || { hold_ok=0; unheld+=("$p"); }
  fi
done

# Only kernels of the running flavour count: a Pi keeps rpi-v8 and rpi-2712
# side by side, and the other one being newer means nothing.
reboot=0
reboot_why=()
[ -e "$R/var/run/reboot-required" ] && { reboot=1; reboot_why+=("reboot-required is set"); }
running=$(uname -r)
newest=$(find "$R/lib/modules" -mindepth 1 -maxdepth 1 -name "*-${running##*-}" -printf '%f\n' 2>/dev/null | sort -V | tail -1)
if [ -n "$newest" ] && [ "$newest" != "$running" ]; then
  reboot=1
  reboot_why+=("kernel $newest installed, $running running")
fi

last_upgrade_date=$(
  for f in "$R"/var/log/apt/history.log*; do
    if [ -e "$f" ]; then zcat -f "$f"; fi
  done | awk '
    /^Start-Date:/ { d = $2 " " $3 }
    /^Commandline:/ && / (full-|dist-)?upgrade( |$)/ { print d }
  ' | sort | tail -1
)
last_upgrade=0
[ -n "$last_upgrade_date" ] && last_upgrade=$(date -d "$last_upgrade_date" +%s)

failed=$(systemctl --failed --no-legend --plain | grep -c . || true)
unhealthy=$(docker ps --filter health=unhealthy --format '{{.Names}}' | paste -sd ' ' -)
restarting=$(docker ps --filter status=restarting --format '{{.Names}}' | paste -sd ' ' -)
disk=$(df -P / | awk 'NR == 2 { sub("%", "", $5); print $5 }')
drift=0
bash "$APPLY_SH" --check >/dev/null 2>&1 || drift=1

blockers=()
if [ "$refreshed" -eq 0 ]; then
  blockers+=("package lists never refreshed by this survey: run it with --refresh")
elif [ $((now - refreshed)) -gt "$LISTS_MAX_AGE" ]; then
  blockers+=("package lists are $(((now - refreshed) / 86400)) days old: run it with --refresh")
fi
[ "$hold_ok" -eq 1 ] || blockers+=("not on hold: ${unheld[*]} (sudo apt-mark hold them first)")
[ "$failed" -eq 0 ] || blockers+=("$failed failed systemd units")
[ -z "$unhealthy" ] || blockers+=("unhealthy containers: $unhealthy")
[ -z "$restarting" ] || blockers+=("restarting containers: $restarting")
[ "$disk" -lt "$DISK_MAX" ] || blockers+=("root filesystem ${disk}% full")
[ "$drift" -eq 0 ] || blockers+=("host differs from hosts/$HOST/rootfs: run hosts/apply.sh --check")

if [ "${#blockers[@]}" -gt 0 ]; then result=BLOCKED; blocked=1
elif [ "$upgradable" -eq 0 ]; then result=UP-TO-DATE; blocked=0
else result=READY; blocked=0; fi

echo "== upgradable packages"
if [ "${#listing[@]}" -gt 0 ]; then printf '%s\n' "${listing[@]}"; else echo "  none"; fi
echo "== reboot pending: $([ "$reboot" -eq 1 ] && echo "yes (${reboot_why[*]})" || echo no)"
echo "== last apt upgrade: ${last_upgrade_date:-none in /var/log/apt/history.log}"
echo "== blockers"
if [ "${#blockers[@]}" -gt 0 ]; then printf '  %s\n' "${blockers[@]}"; else echo "  none"; fi

if [ -n "$TEXTFILE" ]; then
  mkdir -p "$TEXTFILE"
  tmp="$TEXTFILE/.host_update.prom.$$"
  gauge() { printf '# HELP %s %s\n# TYPE %s gauge\n%s %s\n' "$1" "$2" "$1" "$1" "$3"; }
  {
    echo "# HELP host_update_upgradable_packages Packages apt can upgrade, by the class that decides the round."
    echo "# TYPE host_update_upgradable_packages gauge"
    for c in docker reboot k8s other; do
      echo "host_update_upgradable_packages{class=\"$c\"} ${count[$c]}"
    done
    gauge host_update_security_packages "Upgradable packages from a -security suite." "$security"
    gauge host_update_security_pending_since_timestamp_seconds "First survey that saw the current security updates, 0 when none." "$security_since"
    gauge host_update_reboot_pending "1 when reboot-required is set or a newer kernel of the running flavour is installed." "$reboot"
    gauge host_update_hold_ok "0 when kubeadm, kubelet, kubectl, docker-ce or containerd.io is installed and not on hold." "$hold_ok"
    gauge host_update_blocked "1 when the survey found a blocker for an update round." "$blocked"
    gauge host_update_last_upgrade_timestamp_seconds "Start of the last apt upgrade in /var/log/apt/history.log, 0 when none." "$last_upgrade"
    gauge host_update_survey_timestamp_seconds "When the survey last ran." "$now"
  } > "$tmp"
  chmod 644 "$tmp"
  mv "$tmp" "$TEXTFILE/host_update.prom"
fi

reboot_word=no
[ "$reboot" -eq 1 ] && reboot_word=yes
echo "host-update-survey $HOST: $upgradable upgradable (security $security, docker ${count[docker]}, reboot ${count[reboot]}, other ${count[other]}; k8s ${count[k8s]}); reboot pending $reboot_word; blockers ${#blockers[@]}; result $result"
