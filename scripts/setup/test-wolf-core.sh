#!/bin/bash
# Runs a game on a RetroArch core with nobody playing and says whether it
# freezes or exits. Use it on a new core before installing it. Runs on urahara.
# Usage: test-wolf-core.sh CORE.so[.zip] ROM [ROUNDS]
#   ROM is relative to retro/roms, e.g. "gc/Mario Kart - Double Dash!! (USA).rvz"
# Throwaway containers, no network, a copy of the profile: the installed core
# and the saves are never touched. Default ROUNDS=3, about 30 minutes.
# Exit: 0 passed, 1 froze or exited, 2 could not run. FORCE=1 skips the check
# for an open session. Procedure: docs/services/wolf/updating.md
set -euo pipefail

CORE_FILE="${1:-}"
ROM="${2:-}"
ROUNDS="${3:-3}"
SOAK_SECONDS="${SOAK_SECONDS:-420}"
STRESS_SECONDS="${STRESS_SECONDS:-90}"
RETRO="/mnt/games-4tb/retro"
PROFILE="/opt/apps/wolf/profile-data/user/WolfRetroarch/.config/retroarch"
REPO_DIR="${REPO_DIR:-/opt/homelab}"
NAME="wolf-core-test"

die() { echo "Error: $*" >&2; exit 2; }

[[ -f "$CORE_FILE" && -n "$ROM" ]] || die "usage: test-wolf-core.sh CORE.so[.zip] ROM [ROUNDS]"
[[ -f "$RETRO/roms/$ROM" ]] || die "$RETRO/roms/$ROM not found"
if [[ "${FORCE:-0}" != "1" ]] && docker ps --format '{{.Names}}' | grep -q '^Wolf'; then
  die "a Wolf session is open (FORCE=1 to test anyway)"
fi
GAME_IMAGE="$(grep -oE 'ghcr.io/games-on-whales/es-de@sha256:[0-9a-f]{64}' "$REPO_DIR/scripts/setup/setup-wolf-config.sh" | head -1)"
AUDIO_IMAGE="$(docker inspect -f '{{.Config.Image}}' wolf)"
[[ -n "$GAME_IMAGE" && -n "$AUDIO_IMAGE" ]] || die "could not find the ES-DE and Wolf images"

WORK="$(mktemp -d /var/tmp/wolf-core-test.XXXXXX)"
cleanup() {
  docker rm -f "$NAME" "$NAME-audio" >/dev/null 2>&1 || true
  sudo rm -rf "$WORK"
}
trap cleanup EXIT
trap 'exit 130' INT TERM

mkdir -p "$WORK/base/cores" "$WORK/audio"
for item in config system autoconfig assets retroarch.cfg; do
  sudo cp -r "$PROFILE/$item" "$WORK/base/"
done
case "$CORE_FILE" in
  *.zip) python3 -m zipfile -e "$CORE_FILE" "$WORK/base/cores" ;;
  *) cp "$CORE_FILE" "$WORK/base/cores/" ;;
esac
CORE="$(basename "$(find "$WORK/base/cores" -name '*.so*' | head -1)")"
[[ "$CORE" == *_libretro* ]] || die "no *_libretro.so in $CORE_FILE"
SO="${CORE%%_libretro*}_libretro.so"
[[ "$CORE" == "$SO" ]] || mv "$WORK/base/cores/$CORE" "$WORK/base/cores/$SO"
sudo cp "$PROFILE/cores/${SO%.so}.info" "$WORK/base/cores/" 2>/dev/null || true

# The images have no user 1000, and pulse and dbus refuse to run without one.
printf 'root:x:0:0::/root:/bin/bash\nretro:x:1000:1000::/home/retro:/bin/bash\n' > "$WORK/passwd"
cat > "$WORK/start.sh" <<'INNER'
#!/bin/bash
export XDG_RUNTIME_DIR=/tmp/xdg WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1
export WLR_RENDER_DRM_DEVICE=/dev/dri/renderD128
mkdir -p -m 700 "$XDG_RUNTIME_DIR"
for _ in $(seq 1 "$HOGS"); do (while :; do :; done) & done
printf 'output HEADLESS-1 resolution 1920x1080@60Hz\nexec /game.sh\n' > /tmp/sway.cfg
exec timeout "$LIMIT" sway --unsupported-gpu -c /tmp/sway.cfg
INNER
cat > "$WORK/game.sh" <<'INNER'
#!/bin/bash
/usr/bin/retroarch -v -L "/home/retro/.config/retroarch/cores/$SO" "/ROMs/$ROM"
echo "retroarch exit code: $?"
INNER
chmod 755 "$WORK" "$WORK"/*.sh
sudo chown -R 1000:1000 "$WORK"

docker rm -f "$NAME" "$NAME-audio" >/dev/null 2>&1 || true
docker run -d --name "$NAME-audio" --network none --cpus 1 --memory 256m --user 1000:1000 \
  -e HOME=/audio -e XDG_RUNTIME_DIR=/audio \
  -v "$WORK/audio:/audio" -v "$WORK/passwd:/etc/passwd:ro" \
  --entrypoint timeout "$AUDIO_IMAGE" 3h pulseaudio -n --daemonize=no --exit-idle-time=-1 \
  --disable-shm=true -L "module-null-sink sink_name=test rate=48000" \
  -L "module-native-protocol-unix socket=/audio/socket auth-anonymous=1" >/dev/null
sleep 2
sudo test -S "$WORK/audio/socket" || die "the test audio server did not start"

cpu_ticks() {
  cat "/proc/$1"/task/*/stat 2>/dev/null | sed 's/.*) //' | awk '{s += $12 + $13} END {print s + 0}'
}

# run_game LABEL SECONDS HOGS DOCKER_CPU_ARGS...
run_game() {
  local label="$1" seconds="$2" hogs="$3" start pid="" before used low=0 peak=0
  shift 3
  sudo rm -rf "$WORK/run"
  sudo cp -a "$WORK/base" "$WORK/run"
  docker rm -f "$NAME" >/dev/null 2>&1 || true
  # shm: Dolphin maps the console's memory there, the 64 MB default crashes it.
  docker run -d --name "$NAME" --network none "$@" --memory 3g --shm-size 1g \
    --user 1000:1000 --group-add "$(stat -c %g /dev/dri/renderD128)" \
    --cap-add SYS_PTRACE --device /dev/dri \
    -e HOME=/home/retro -e PULSE_SERVER=unix:/audio/socket \
    -e "SO=$SO" -e "ROM=$ROM" -e "HOGS=$hogs" -e "LIMIT=$((seconds + 120))" \
    -v "$WORK/run:/home/retro/.config/retroarch" -v "$WORK/audio:/audio" \
    -v "$WORK/passwd:/etc/passwd:ro" -v "$WORK/start.sh:/start.sh:ro" -v "$WORK/game.sh:/game.sh:ro" \
    -v "$RETRO/roms:/ROMs:ro" -v "$RETRO/bios:/home/retro/bioses:ro" -v "$RETRO/bios/mame:/bios-mame:ro" \
    --entrypoint bash "$GAME_IMAGE" /start.sh >/dev/null

  start=$SECONDS
  while (( SECONDS - start < seconds )); do
    pid="$(docker top "$NAME" -eo pid,comm 2>/dev/null | awk '$2 == "retroarch" {print $1; exit}')" || true
    if [[ -z "$pid" ]]; then
      if (( SECONDS - start > 20 )); then
        echo "$(date +%T) $label: EXITED after $((SECONDS - start))s"
        docker logs --tail 15 "$NAME" 2>&1 | cut -c1-200
        return 1
      fi
      sleep 2
      continue
    fi
    before="$(cpu_ticks "$pid")"
    sleep 5
    used=$(( ($(cpu_ticks "$pid") - before) / 5 ))
    (( used > peak )) && peak=$used
    # A frozen game falls to about 0% of a core; 30 s rules out a loading screen.
    if (( used < 3 )); then low=$((low + 1)); else low=0; fi
    if (( low >= 6 )); then
      echo "$(date +%T) $label: FROZEN after $((SECONDS - start))s"
      return 1
    fi
  done
  if (( peak < 5 )); then
    echo "$(date +%T) $label: the game never ran (peak ${peak}% of a core)"
    return 1
  fi
  echo "$(date +%T) $label: ok, ${seconds}s, peak ${peak}% of a core"
}

echo "core: $SO ($(sudo sha256sum "$WORK/base/cores/$SO" | cut -c1-16)), game: $ROM"
# A busy CPU is what exposed the Dolphin deadlock within seconds.
for i in $(seq 1 "$ROUNDS"); do
  run_game "stress $i/$ROUNDS" "$STRESS_SECONDS" 8 --cpuset-cpus 14,15 || { echo "RESULT: FAILED"; exit 1; }
done
for i in $(seq 1 "$ROUNDS"); do
  run_game "normal $i/$ROUNDS" "$SOAK_SECONDS" 0 --cpus 4 || { echo "RESULT: FAILED"; exit 1; }
done
echo "RESULT: PASSED"
