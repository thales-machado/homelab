#!/usr/bin/env bats
load helper

setup() {
  setup_stubs
  export REPO_DIR="$BATS_TEST_TMPDIR/repo"
  export APPS_DIR="$BATS_TEST_TMPDIR/apps"
  mkdir -p "$REPO_DIR/scripts/setup/keepalived" "$REPO_DIR/scripts/networking" "$REPO_DIR/hosts/testhost"
  cp "$REPO/scripts/setup/keepalived/keepalived-zangetsu.conf" "$REPO_DIR/scripts/setup/keepalived/keepalived-testhost.conf"
  cp "$REPO/scripts/networking/keepalived-check-pihole.sh" "$REPO_DIR/scripts/networking/"
  export HOMELAB_ENV="$REPO_DIR/hosts/testhost/.env"
  printf 'KEEPALIVED_VRRP_PASS=abc123\n' > "$HOMELAB_ENV"
}

auth_pass() { awk '$1 == "auth_pass" {print $2}' "$APPS_DIR/keepalived/keepalived.conf"; }

@test "renders the config with the password and installs the track script" {
  run bash "$REPO/scripts/setup/setup-keepalived.sh"
  [ "$status" -eq 0 ]
  [ "$(auth_pass)" = "abc123" ]
  [ "$(grep -c __VRRP_PASS__ "$APPS_DIR/keepalived/keepalived.conf")" -eq 0 ]
  [ "$(stat -c %a "$APPS_DIR/keepalived/keepalived.conf")" = "600" ]
  [ "$(stat -c %a "$APPS_DIR/keepalived/check-pihole.sh")" = "755" ]
}

@test "sed metacharacters in the password are written literally" {
  for p in 'a/b&c\d' 'k=v=w' '$x`y`\&'; do
    printf 'KEEPALIVED_VRRP_PASS=%s\n' "$p" > "$HOMELAB_ENV"
    run bash "$REPO/scripts/setup/setup-keepalived.sh"
    [ "$status" -eq 0 ]
    [ "$(auth_pass)" = "$p" ]
  done
}

@test "password longer than 8 characters is cut to the 8 VRRP uses, with a warning" {
  printf 'KEEPALIVED_VRRP_PASS=12345678#9 abc\n' > "$HOMELAB_ENV"
  run bash "$REPO/scripts/setup/setup-keepalived.sh"
  [ "$status" -eq 0 ]
  [[ "$output" == *"VRRP uses only the first 8"* ]]
  [ "$(auth_pass)" = "12345678" ]
}

@test "password with keepalived syntax characters fails" {
  for p in 'ab#c' 'ab!c' 'a b' 'a"b'; do
    printf 'KEEPALIVED_VRRP_PASS=%s\n' "$p" > "$HOMELAB_ENV"
    run bash "$REPO/scripts/setup/setup-keepalived.sh"
    [ "$status" -eq 1 ]
  done
}

@test "missing password fails" {
  printf 'TZ=UTC\n' > "$HOMELAB_ENV"
  run bash "$REPO/scripts/setup/setup-keepalived.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"KEEPALIVED_VRRP_PASS not found"* ]]
}

@test "template without exactly one placeholder fails" {
  echo "auth_pass __VRRP_PASS__" >> "$REPO_DIR/scripts/setup/keepalived/keepalived-testhost.conf"
  run bash "$REPO/scripts/setup/setup-keepalived.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"exactly once"* ]]
}

@test "replaces the directory Docker creates for a missing single-file mount" {
  mkdir -p "$APPS_DIR/keepalived/check-pihole.sh"
  run bash "$REPO/scripts/setup/setup-keepalived.sh"
  [ "$status" -eq 0 ]
  [ -f "$APPS_DIR/keepalived/check-pihole.sh" ]
}

@test "reads HOMELAB_ENV from /etc/environment when sudo dropped it" {
  printf 'HOMELAB_ENV="%s"\n' "$HOMELAB_ENV" > "$BATS_TEST_TMPDIR/environment"
  run env -u HOMELAB_ENV ETC_ENVIRONMENT="$BATS_TEST_TMPDIR/environment" bash "$REPO/scripts/setup/setup-keepalived.sh"
  [ "$status" -eq 0 ]
  [ "$(auth_pass)" = "abc123" ]
}

@test "host without a versioned config fails" {
  export HOMELAB_ENV="$REPO_DIR/hosts/otherhost/.env"
  mkdir -p "$REPO_DIR/hosts/otherhost"
  printf 'KEEPALIVED_VRRP_PASS=abc\n' > "$HOMELAB_ENV"
  run bash "$REPO/scripts/setup/setup-keepalived.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"no versioned config"* ]]
}
