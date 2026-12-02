#!/usr/bin/env bats
load helper

setup() {
  setup_stubs
  H="$BATS_TEST_TMPDIR/hosts"
  ROOTFS="$H/testhost/rootfs"
  mkdir -p "$ROOTFS/etc/systemd/system" "$ROOTFS/etc/sysctl.d"
  cp "$REPO/hosts/apply.sh" "$H/"
  printf '[Service]\nExecStart=/bin/true\n[Install]\nWantedBy=multi-user.target\n' > "$ROOTFS/etc/systemd/system/demo.service"
  printf '[Mount]\nWhere=/mnt/games-4tb\n' > "$ROOTFS/etc/systemd/system/mnt-games-4tb.mount"
  printf 'net.ipv4.ip_forward = 1\n' > "$ROOTFS/etc/sysctl.d/90-test.conf"
  export APPLY_HOST=testhost DEST_ROOT="$BATS_TEST_TMPDIR/dest"
  mkdir -p "$DEST_ROOT/etc/systemd/system"
}

add_boot_file() {
  mkdir -p "$ROOTFS/boot/firmware"
  printf 'console=tty1\n' > "$ROOTFS/boot/firmware/cmdline.txt"
}

@test "unknown mode is rejected" {
  run bash "$H/apply.sh" --force
  [ "$status" -eq 2 ]
}

@test "host without rootfs fails" {
  APPLY_HOST=nohost run bash "$H/apply.sh" --check
  [ "$status" -eq 1 ]
  [[ "$output" == *"no rootfs"* ]]
}

@test "--check on a clean host reports every file missing and changes nothing" {
  run bash "$H/apply.sh" --check
  [ "$status" -eq 1 ]
  [[ "$output" == *"MISSING: $DEST_ROOT/etc/systemd/system/demo.service"* ]]
  [ ! -e "$DEST_ROOT/etc/systemd/system/demo.service" ]
  [ ! -s "$STUB_DIR/calls" ]
}

@test "--apply installs, then --check is clean" {
  run bash "$H/apply.sh" --apply
  [ "$status" -eq 0 ]
  cmp "$ROOTFS/etc/sysctl.d/90-test.conf" "$DEST_ROOT/etc/sysctl.d/90-test.conf"
  run bash "$H/apply.sh" --check
  [ "$status" -eq 0 ]
  [[ "$output" == *"OK: testhost"* ]]
}

@test "a .mount is installed under the escaped name from Where=" {
  run bash "$H/apply.sh" --apply
  [ -f "$DEST_ROOT/etc/systemd/system/mnt-games\\x2d4tb.mount" ]
  [ ! -e "$DEST_ROOT/etc/systemd/system/mnt-games-4tb.mount" ]
}

@test "--apply reloads systemd, enables units with [Install] and applies sysctl, restarts nothing" {
  run bash "$H/apply.sh" --apply
  grep -qx 'systemctl daemon-reload' "$STUB_DIR/calls"
  grep -qx 'systemctl reenable demo.service' "$STUB_DIR/calls"
  grep -qx 'sysctl --system' "$STUB_DIR/calls"
  [ "$(grep -c restart "$STUB_DIR/calls")" -eq 0 ]
}

@test "files under /boot are never installed, and stay as drift" {
  add_boot_file
  run bash "$H/apply.sh" --apply
  [ ! -e "$DEST_ROOT/boot/firmware/cmdline.txt" ]
  [[ "$output" == *"cmdline.txt: not installed automatically"* ]]
  run bash "$H/apply.sh" --check
  [ "$status" -eq 1 ]
}

@test "a changed file shows the diff and --apply replaces it" {
  bash "$H/apply.sh" --apply
  printf 'net.ipv4.ip_forward = 0\n' > "$DEST_ROOT/etc/sysctl.d/90-test.conf"
  run bash "$H/apply.sh" --check
  [[ "$output" == *"DIFFERS: $DEST_ROOT/etc/sysctl.d/90-test.conf"* ]]
  [[ "$output" == *"+net.ipv4.ip_forward = 1"* ]]
  bash "$H/apply.sh" --apply
  cmp "$ROOTFS/etc/sysctl.d/90-test.conf" "$DEST_ROOT/etc/sysctl.d/90-test.conf"
}

@test "a symlink to the repo is replaced by a copy" {
  ln -s "$ROOTFS/etc/systemd/system/demo.service" "$DEST_ROOT/etc/systemd/system/demo.service"
  run bash "$H/apply.sh" --check
  [[ "$output" == *"SYMLINK"* ]]
  bash "$H/apply.sh" --apply
  [ ! -L "$DEST_ROOT/etc/systemd/system/demo.service" ]
}

@test "a unit on the host that the repo does not know is reported" {
  touch "$DEST_ROOT/etc/systemd/system/stray.service"
  run bash "$H/apply.sh" --check
  [ "$status" -eq 1 ]
  [[ "$output" == *"NOT IN REPO: $DEST_ROOT/etc/systemd/system/stray.service"* ]]
}
