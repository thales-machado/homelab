#!/bin/sh
# Runs bao agent and restarts it, inside the container, when its config or a
# template changes on disk. The agent reads agent.hcl and the templates only at
# start, and a deploy that changes only those files does not recreate the
# container (its compose definition is the same), so without this a new
# template waited for someone to remember `docker restart bao-agent`.
# Restarting the process, not the container, keeps the restart counter (and the
# RESTART alert) quiet.
set -u

config_hash() {
  find /config -type f -exec sha256sum {} + | sort | sha256sum
}

pid=""
trap '[ -n "$pid" ] && kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null; exit 0' TERM INT

while :; do
  current=$(config_hash)
  bao agent -config=/config/agent.hcl &
  pid=$!
  changed=0
  while kill -0 "$pid" 2>/dev/null; do
    sleep 30
    if [ "$(config_hash)" != "$current" ]; then
      echo "run.sh: config changed, restarting bao agent"
      changed=1
      kill "$pid"
      wait "$pid" 2>/dev/null
      break
    fi
  done
  if [ "$changed" -eq 0 ]; then
    # the agent stopped on its own: let Docker see it and restart the container
    wait "$pid"
    exit $?
  fi
done
