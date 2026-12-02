#!/usr/bin/env bats
load helper

SCRIPT="$REPO/scripts/monitoring/host-update-survey.sh"

setup() {
  setup_stubs
  export SURVEY_ROOT="$BATS_TEST_TMPDIR/root" SURVEY_HOST=testhost
  export APPLY_SH="$BATS_TEST_TMPDIR/apply.sh"
  printf 'exit "${STUB_APPLY_RC:-0}"\n' > "$APPLY_SH"
  mkdir -p "$SURVEY_ROOT/lib/modules/6.12.57+deb13-amd64" "$SURVEY_ROOT/var/log/apt"
  export STUB_APT_LIST='Listing...
docker-ce/trixie 5:29.1.0-1~debian.13~trixie amd64 [upgradable from: 5:29.0.0-1~debian.13~trixie]
linux-image-amd64/trixie-security 6.12.60-1 amd64 [upgradable from: 6.12.57-1]
curl/trixie-security,trixie-updates 8.14.1-3 amd64 [upgradable from: 8.14.1-2]
vim/trixie 2:9.1.1230-3 amd64 [upgradable from: 2:9.1.1230-2]
kubelet/unknown 1.34.2-1.1 amd64 [upgradable from: 1.34.1-1.1]
'
  TF="$BATS_TEST_TMPDIR/textfile"
}

summary() { tail -1 <<<"$output"; }
metric() { awk -v m="$1" '$1 == m { print $2 }' "$TF/host_update.prom"; }

@test "classifies every upgradable package and is READY on a healthy host" {
  run bash "$SCRIPT" --refresh
  [ "$status" -eq 0 ]
  [ "$(summary)" = "host-update-survey testhost: 4 upgradable (security 2, docker 1, reboot 1, other 2; k8s 1); reboot pending no; blockers 0; result READY" ]
  [[ "$output" == *"[reboot, security] linux-image-amd64/"* ]]
  grep -qx 'apt-get -o DPkg::Lock::Timeout=300 update -qq' "$STUB_DIR/calls"
}

@test "installs nothing" {
  run bash "$SCRIPT" --refresh
  [ "$(grep -c -E 'upgrade|install|remove' "$STUB_DIR/calls")" -eq 0 ]
}

@test "without a refresh, the package lists cannot be trusted" {
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  [[ "$output" == *"run it with --refresh"* ]]
  [[ "$(summary)" == *"result BLOCKED" ]]
}

@test "lists older than two days block the round" {
  mkdir -p "$SURVEY_ROOT/var/lib/host-update"
  touch -d '3 days ago' "$SURVEY_ROOT/var/lib/host-update/apt-refreshed"
  run bash "$SCRIPT"
  [[ "$output" == *"package lists are 3 days old"* ]]
}

@test "nothing to upgrade but Kubernetes is UP-TO-DATE" {
  export STUB_APT_LIST='kubelet/unknown 1.34.2-1.1 amd64 [upgradable from: 1.34.1-1.1]
'
  run bash "$SCRIPT" --refresh
  [[ "$(summary)" == *"0 upgradable"*"k8s 1"*"result UP-TO-DATE" ]]
}

@test "an installed Kubernetes or Docker engine package off hold blocks the round" {
  export STUB_INSTALLED="kubeadm kubelet kubectl docker-ce containerd.io"
  export STUB_HOLD=$'kubeadm\nkubectl\ndocker-ce\n'
  run bash "$SCRIPT" --refresh --textfile "$TF"
  [ "$status" -eq 0 ]
  [[ "$output" == *"not on hold: kubelet containerd.io"* ]]
  [ "$(metric host_update_hold_ok)" = 0 ]
  export STUB_HOLD=$'kubeadm\nkubectl\nkubelet\ndocker-ce\ncontainerd.io\n'
  run bash "$SCRIPT" --refresh --textfile "$TF"
  [ "$(metric host_update_hold_ok)" = 1 ]
  [[ "$(summary)" == *"result READY" ]]
}

@test "a newer kernel of the running flavour means a reboot is pending" {
  mkdir -p "$SURVEY_ROOT/lib/modules/6.12.60+deb13-amd64"
  run bash "$SCRIPT" --refresh
  [[ "$output" == *"kernel 6.12.60+deb13-amd64 installed, 6.12.57+deb13-amd64 running"* ]]
  [[ "$(summary)" == *"reboot pending yes"* ]]
}

@test "a newer kernel of another flavour is ignored" {
  export STUB_KERNEL=6.12.47+rpt-rpi-2712
  mkdir -p "$SURVEY_ROOT/lib/modules/6.12.47+rpt-rpi-2712" "$SURVEY_ROOT/lib/modules/6.12.50+rpt-rpi-v8"
  run bash "$SCRIPT" --refresh
  [[ "$(summary)" == *"reboot pending no"* ]]
}

@test "reboot-required means a reboot is pending" {
  mkdir -p "$SURVEY_ROOT/var/run"
  touch "$SURVEY_ROOT/var/run/reboot-required"
  run bash "$SCRIPT" --refresh
  [[ "$(summary)" == *"reboot pending yes"* ]]
}

@test "failed units, unhealthy or restarting containers and rootfs drift block the round" {
  export STUB_FAILED_UNITS=$'foo.service loaded failed failed Foo\n' \
    STUB_UNHEALTHY=$'immich\n' STUB_RESTARTING=$'n8n\n' STUB_APPLY_RC=1
  run bash "$SCRIPT" --refresh
  [ "$status" -eq 0 ]
  [[ "$output" == *"1 failed systemd units"* ]]
  [[ "$output" == *"unhealthy containers: immich"* ]]
  [[ "$output" == *"restarting containers: n8n"* ]]
  [[ "$output" == *"differs from hosts/testhost/rootfs"* ]]
  [[ "$(summary)" == *"blockers 4; result BLOCKED" ]]
}

@test "the textfile carries every metric, written whole" {
  run bash "$SCRIPT" --refresh --textfile "$TF"
  [ "$(metric 'host_update_upgradable_packages{class="docker"}')" = 1 ]
  [ "$(metric 'host_update_upgradable_packages{class="other"}')" = 2 ]
  [ "$(metric host_update_security_packages)" = 2 ]
  [ "$(metric host_update_blocked)" = 0 ]
  [ "$(metric host_update_survey_timestamp_seconds)" -gt 0 ]
  [ "$(find "$TF" -name '.host_update*' | wc -l)" -eq 0 ]
}

@test "security updates keep the date they were first seen, and lose it once applied" {
  mkdir -p "$SURVEY_ROOT/var/lib/host-update"
  echo 1700000000 > "$SURVEY_ROOT/var/lib/host-update/security-since"
  run bash "$SCRIPT" --refresh --textfile "$TF"
  [ "$(metric host_update_security_pending_since_timestamp_seconds)" = 1700000000 ]
  export STUB_APT_LIST='vim/trixie 2:9.1.1230-3 amd64 [upgradable from: 2:9.1.1230-2]
'
  run bash "$SCRIPT" --refresh --textfile "$TF"
  [ "$(metric host_update_security_pending_since_timestamp_seconds)" = 0 ]
}

@test "the last upgrade comes from apt history, rotated logs included" {
  printf 'Start-Date: 2026-10-01  10:00:00\nCommandline: apt full-upgrade -y\nEnd-Date: 2026-10-01  10:05:00\n' \
    | gzip > "$SURVEY_ROOT/var/log/apt/history.log.1.gz"
  printf 'Start-Date: 2026-11-20  09:00:00\nCommandline: apt install jq\nEnd-Date: 2026-11-20  09:00:10\n' \
    > "$SURVEY_ROOT/var/log/apt/history.log"
  run bash "$SCRIPT" --refresh --textfile "$TF"
  [[ "$output" == *"last apt upgrade: 2026-10-01 10:00:00"* ]]
  [ "$(metric host_update_last_upgrade_timestamp_seconds)" = "$(date -d '2026-10-01 10:00:00' +%s)" ]
}

@test "unknown option is rejected" {
  run bash "$SCRIPT" --apply
  [ "$status" -eq 2 ]
}
