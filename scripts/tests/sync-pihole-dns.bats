#!/usr/bin/env bats
load helper

SCRIPT="$REPO/scripts/networking/sync-pihole-dns.sh"

setup() {
  setup_stubs
  export PIHOLE_ENV_FILE="$BATS_TEST_TMPDIR/.env"
  export DNS_FILE="$BATS_TEST_DIRNAME/fixtures/pihole-dns.yaml"
  export PIHOLE_URL="http://pihole.test"
  export STUB_AUTH_RESPONSE='{"session":{"sid":"sid123"}}'
  export STUB_PATCH_RESPONSE='{"config":{"dns":{"hosts":["x","y","z"]}}}'
  printf 'TZ=UTC\nADMIN_PASSWORD=secret\n' > "$PIHOLE_ENV_FILE"
}

body() { tail -n +2 "$STUB_DIR/curl.$1"; }

@test "applies every record from the yaml and triggers the replica sync" {
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  run jq -c '.config.dns.hosts' < <(body 1)
  [ "$output" = '["192.168.15.214 a.lan.thalespm.me","192.168.15.241 b.lan.thalespm.me","192.168.15.215 urahara.lan.thalespm.me"]' ]
  grep -q 'X-FTL-SID: sid123' "$STUB_DIR/curl.1"
  grep -q 'docker restart nebula-sync' "$STUB_DIR/calls"
}

@test "the password reaches the API unchanged, whatever it contains" {
  for p in "${HOSTILE_PASSWORDS[@]}"; do
    find "${STUB_DIR:?}" -name 'curl.*' -delete
    printf 'ADMIN_PASSWORD=%s\n' "$p" > "$PIHOLE_ENV_FILE"
    run bash "$SCRIPT"
    [ "$status" -eq 0 ]
    [ "$(body 0 | jq -r .password)" = "$p" ]
  done
}

@test "the password never appears in curl's arguments" {
  run bash "$SCRIPT"
  [ "$(head -1 "$STUB_DIR/curl.0" | grep -c secret)" -eq 0 ]
}

@test "failed login stops before any change" {
  export STUB_AUTH_RESPONSE='{"session":{"valid":false,"sid":null}}'
  run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [ ! -e "$STUB_DIR/curl.1" ]
}

@test "a PATCH that applies nothing is an error" {
  export STUB_PATCH_RESPONSE='{"error":{"key":"bad_request"}}'
  run bash "$SCRIPT"
  [ "$status" -eq 1 ]
}

@test "an invalid yaml never reaches Pi-hole" {
  export DNS_FILE="$BATS_TEST_TMPDIR/bad.yaml"
  sed 's/192.168.15.241/192.168.15.50/' "$BATS_TEST_DIRNAME/fixtures/pihole-dns.yaml" > "$DNS_FILE"
  run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [ -z "$(find "$STUB_DIR" -name 'curl.*')" ]
}

@test "missing password fails" {
  printf 'TZ=UTC\n' > "$PIHOLE_ENV_FILE"
  run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"ADMIN_PASSWORD not found"* ]]
}
