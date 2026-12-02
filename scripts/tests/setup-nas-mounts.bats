#!/usr/bin/env bats
load helper

setup() {
  setup_stubs
  export REPO_DIR="$BATS_TEST_TMPDIR/repo"
  export SYSTEMD_DIR="$BATS_TEST_TMPDIR/systemd"
  export CRED_FILE="$BATS_TEST_TMPDIR/nas-credentials"
  units="$REPO_DIR/hosts/testhost/rootfs/etc/systemd/system"
  mkdir -p "$units" "$SYSTEMD_DIR"
  printf '[Mount]\nWhere=/mnt/games-4tb\n' > "$units/mnt-games-4tb.mount"
  printf '[Mount]\nWhere=/mnt/media/immich\n' > "$units/mnt-media-immich.mount"
  touch "$SYSTEMD_DIR/mnt-games\\x2d4tb.mount"
  export HOMELAB_ENV="$REPO_DIR/hosts/testhost/.env"
  printf 'QNAP_USER=nasuser\nQNAP_PASSWORD=secret\n' > "$HOMELAB_ENV"
}

install_immich_unit() { touch "$SYSTEMD_DIR/mnt-media-immich.mount"; }

@test "writes the credentials file with mode 600" {
  install_immich_unit
  run bash "$REPO/scripts/setup/setup-nas-mounts.sh"
  [ "$status" -eq 0 ]
  [ "$(cat "$CRED_FILE")" = "$(printf 'username=nasuser\npassword=secret\ndomain=WORKGROUP')" ]
  [ "$(stat -c %a "$CRED_FILE")" = "600" ]
}

@test "the password is written unchanged, whatever it contains" {
  install_immich_unit
  for p in "${HOSTILE_PASSWORDS[@]}"; do
    printf 'QNAP_USER=nasuser\nQNAP_PASSWORD=%s\n' "$p" > "$HOMELAB_ENV"
    run bash "$REPO/scripts/setup/setup-nas-mounts.sh"
    [ "$status" -eq 0 ]
    [ "$(sed -n 's/^password=//p' "$CRED_FILE")" = "$p" ]
  done
}

@test "enables each mount under the name systemd derives from Where=" {
  install_immich_unit
  run bash "$REPO/scripts/setup/setup-nas-mounts.sh"
  [ "$status" -eq 0 ]
  grep -qF 'systemctl enable --now mnt-games\x2d4tb.mount' "$STUB_DIR/calls"
  grep -qF 'systemctl enable --now mnt-media-immich.mount' "$STUB_DIR/calls"
}

@test "a unit not installed by apply.sh stops the script" {
  run bash "$REPO/scripts/setup/setup-nas-mounts.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"not installed"* ]]
}

@test "missing credentials fail with a clear message" {
  printf 'QNAP_USER=nasuser\n' > "$HOMELAB_ENV"
  run bash "$REPO/scripts/setup/setup-nas-mounts.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"QNAP_USER or QNAP_PASSWORD not found"* ]]
  [ ! -e "$CRED_FILE" ]
}
