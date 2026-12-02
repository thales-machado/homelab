#!/usr/bin/env bash
# Compare or install hosts/<host>/rootfs/ onto the host it runs on.
#   sudo bash hosts/apply.sh --check   # read-only: show drift between repo and host
#   sudo bash hosts/apply.sh --apply   # install changed files, daemon-reload, sysctl --system
# Never restarts Docker or any running unit; it prints what needs a restart or reboot.
set -euo pipefail

MODE="${1:---check}"
case "$MODE" in --check|--apply) ;; *) echo "usage: $0 [--check|--apply]"; exit 2 ;; esac
# DEST_ROOT and APPLY_HOST exist for scripts/tests/: install into a scratch
# tree as a normal user. Production leaves both unset.
DEST_ROOT="${DEST_ROOT:-}"
OWNER=(-o root -g root)
if [ -n "$DEST_ROOT" ]; then OWNER=(); else
  [ "$(id -u)" -eq 0 ] || { echo "run with sudo"; exit 1; }
fi

HOST="${APPLY_HOST:-$(hostname)}"
ROOT="$(cd "$(dirname "$0")" && pwd)/$HOST/rootfs"
[ -d "$ROOT" ] || { echo "no rootfs for host '$HOST' at $ROOT"; exit 1; }

# Windows checkouts cannot hold a backslash in a file name, so .mount units are
# versioned under a readable name and installed under the name systemd derives
# from Where= (/mnt/games-4tb -> mnt-games\x2d4tb.mount).
dest_for() {
  local rel="$1" src="$ROOT/$1"
  if [[ "$rel" == etc/systemd/system/*.mount ]]; then
    local where; where=$(sed -n 's/^Where=//p' "$src")
    echo "$DEST_ROOT/etc/systemd/system/$(systemd-escape -p --suffix=mount "$where")"
  else
    echo "$DEST_ROOT/$rel"
  fi
}

drift=0; changed=(); notes=()
while IFS= read -r -d '' src; do
  rel="${src#"$ROOT"/}"
  [[ "$(basename "$rel")" == .gitkeep ]] && continue
  dest="$(dest_for "$rel")"
  if [ -f "$dest" ] && [ ! -L "$dest" ] && cmp -s "$src" "$dest"; then
    continue
  fi
  drift=1
  if [ -L "$dest" ]; then state="SYMLINK -> $(readlink "$dest")"
  elif [ -e "$dest" ]; then state="DIFFERS"
  else state="MISSING"; fi
  echo "== $state: $dest"
  [ "$state" = "DIFFERS" ] && diff -u "$dest" "$src" | sed 's/^/   /' || true
  if [ "$MODE" = "--apply" ]; then
    if [[ "$dest" == "$DEST_ROOT"/boot/* ]]; then
      notes+=("$dest: not installed automatically, copy by hand and reboot")
      continue
    fi
    [ -L "$dest" ] && rm -f "$dest"
    install -D -m 0644 "${OWNER[@]}" "$src" "$dest"
    changed+=("$dest")
  fi
done < <(find "$ROOT" -type f -print0 | sort -z)

# Unit files on the host that the repo does not know about.
while IFS= read -r unit; do
  name="$(basename "$unit")"
  found=0
  while IFS= read -r -d '' src; do
    rel="${src#"$ROOT"/}"
    [ "$(basename "$(dest_for "$rel")")" = "$name" ] && { found=1; break; }
  done < <(find "$ROOT/etc/systemd/system" -maxdepth 1 -type f -print0 2>/dev/null)
  [ $found -eq 0 ] && { echo "== NOT IN REPO: $unit"; drift=1; }
done < <(find "$DEST_ROOT/etc/systemd/system" -maxdepth 1 -type f \( -name '*.service' -o -name '*.timer' -o -name '*.mount' -o -name '*.automount' -o -name '*.path' -o -name '*.socket' \) | sort)

if [ "$MODE" = "--check" ]; then
  [ $drift -eq 0 ] && echo "OK: $HOST matches hosts/$HOST/rootfs" || echo "DRIFT on $HOST (run with --apply to install the repo version)"
  exit $drift
fi

[ ${#changed[@]} -eq 0 ] && { echo "nothing to install"; exit 0; }
systemctl daemon-reload
for f in "${changed[@]}"; do
  case "${f#"$DEST_ROOT"}" in
    /etc/systemd/system/*.d/*) notes+=("$f: drop-in, takes effect when its unit restarts") ;;
    /etc/systemd/system/*.timer)
      systemctl reenable "$(basename "$f")" && systemctl restart "$(basename "$f")"
      notes+=("$f: installed, enabled and started") ;;
    /etc/systemd/system/*)
      if grep -q '^\[Install\]' "$f"; then
        systemctl reenable "$(basename "$f")"
        notes+=("$f: installed and enabled, not (re)started")
      else
        notes+=("$f: installed (no [Install] section), not (re)started")
      fi ;;
    /etc/sysctl.d/*) sysctl --system >/dev/null; notes+=("$f: applied with sysctl --system") ;;
    /etc/systemd/network/*|/etc/modules-load.d/*|/etc/network/*) notes+=("$f: takes effect on next reboot") ;;
    /etc/docker/*) notes+=("$f: takes effect on next Docker restart") ;;
    /etc/environment) notes+=("$f: takes effect on next login or unit start") ;;
  esac
done
printf '%s\n' "${notes[@]}"
