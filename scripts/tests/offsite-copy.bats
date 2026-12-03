#!/usr/bin/env bats
load helper

SCRIPT="$REPO/scripts/backup/offsite-copy.sh"
GB=1073741824

setup() {
  setup_stubs
  export ENV_FILE="$BATS_TEST_TMPDIR/.env" SOURCE_REPO=/repo OFFSITE_MAX_GB=40
  printf 'CF_ACCOUNT_ID=acc123\nRESTIC_R2_ACCESS_KEY_ID=kid\nRESTIC_R2_SECRET_ACCESS_KEY=ksecret\nRESTIC_PASSWORD=pw\n' > "$ENV_FILE"
  export STUB_SRC_BYTES=$((22 * GB)) STUB_DST_BYTES=$((21 * GB)) STUB_OFFSITE_EXISTS=1
}

calls() { cat "$STUB_DIR/calls"; }

@test "copies the latest snapshot of the host to its prefix in the bucket and applies retention" {
  run bash "$SCRIPT" zangetsu
  [ "$status" -eq 0 ]
  grep -qF 'restic [s3:https://acc123.r2.cloudflarestorage.com/homelab-backup/zangetsu] copy --from-repo /repo --host zangetsu latest' "$STUB_DIR/calls"
  grep -qF 'forget --host zangetsu --keep-weekly 8 --keep-monthly 6 --prune' "$STUB_DIR/calls"
  [ "$(tail -1 <<<"$output")" = "offsite-copy zangetsu: source 22 GB, off-site 21 GB, limit 40 GB; result OK" ]
}

@test "the first run initializes with the source chunker parameters" {
  unset STUB_OFFSITE_EXISTS
  run bash "$SCRIPT" zangetsu
  [ "$status" -eq 0 ]
  grep -qF 'init --from-repo /repo --copy-chunker-params' "$STUB_DIR/calls"
}

@test "an existing off-site repository is never initialized again" {
  run bash "$SCRIPT" zangetsu
  [ "$(calls | grep -c ' init ')" -eq 0 ]
}

@test "a source above the limit copies nothing" {
  export STUB_SRC_BYTES=$((41 * GB))
  run bash "$SCRIPT" zangetsu
  [ "$status" -eq 1 ]
  [[ "$output" == *"above OFFSITE_MAX_GB=40; nothing copied"* ]]
  [ "$(calls | grep -c -E ' (init|copy|forget) ')" -eq 0 ]
}

@test "an off-site repository still above the limit after prune fails the run" {
  export STUB_DST_BYTES=$((45 * GB))
  run bash "$SCRIPT" zangetsu
  [ "$status" -eq 1 ]
  [[ "$output" == *"off-site repository is 45 GB after prune"* ]]
}

@test "credentials reach restic from the .env, never from the command line" {
  run bash "$SCRIPT" zangetsu
  [ "$(calls | grep -c -E 'ksecret|kid|pw')" -eq 0 ]
}

@test "missing R2 credentials fail before restic runs" {
  printf 'CF_ACCOUNT_ID=acc123\nRESTIC_PASSWORD=pw\n' > "$ENV_FILE"
  run bash "$SCRIPT" zangetsu
  [ "$status" -eq 1 ]
  [[ "$output" == *"RESTIC_R2_SECRET_ACCESS_KEY missing"* ]]
  [ ! -s "$STUB_DIR/calls" ]
}
