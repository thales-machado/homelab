#!/bin/sh
# Closes the Wolf apps left open with nobody connected (urahara). Wolf keeps an
# app alive after Moonlight closes, so that it can be resumed, and has no
# timeout. Run daily by the wolf-idle-stop DAG. Does nothing while someone is
# connected to an app. DRY_RUN=1 only prints. Needs sudo (Wolf's API socket).
set -eu

SOCKET="${WOLF_SOCKET:-/opt/apps/wolf/run/wolf.sock}"
DRY_RUN="${DRY_RUN:-0}"

api() { sudo curl -fsS --max-time 20 --unix-socket "$SOCKET" "$@"; }
post() {
  api -X POST -H "Content-Type: application/json" -d "$2" "http://localhost/api/v1/$1" | jq -e '.success' >/dev/null
}

lobbies="$(api http://localhost/api/v1/lobbies)"
sessions="$(api http://localhost/api/v1/sessions)"

if [ "$(echo "$lobbies" | jq '[.lobbies[] | select(.connected_sessions | length > 0)] | length')" != "0" ]; then
  echo "someone is connected, nothing to do"
  exit 0
fi

for id in $(echo "$lobbies" | jq -r '.lobbies[].id'); do
  echo "closing app $id"
  [ "$DRY_RUN" = "1" ] && continue
  # RetroArch writes its save state when told to quit; stopping the app kills it.
  app="$(docker ps --format '{{.Names}}' | grep "_${id}\$" || true)"
  if [ -n "$app" ] && docker exec "$app" pkill -TERM retroarch; then sleep 10; fi
  post lobbies/stop "{\"lobby_id\":\"$id\"}"
done

for id in $(echo "$sessions" | jq -r '.sessions[].client_id'); do
  echo "closing session $id"
  [ "$DRY_RUN" = "1" ] && continue
  post sessions/stop "{\"session_id\":\"$id\"}"
done
