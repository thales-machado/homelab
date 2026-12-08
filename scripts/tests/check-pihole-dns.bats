#!/usr/bin/env bats
load helper

CHECK="$REPO/scripts/checks/check-pihole-dns.py"

setup() {
  F="$BATS_TEST_TMPDIR/pihole-dns.yaml"
  cp "$BATS_TEST_DIRNAME/fixtures/pihole-dns.yaml" "$F"
}

@test "the real pihole-dns.yaml is valid" {
  run python3 "$CHECK"
  [ "$status" -eq 0 ]
}

@test "a valid file passes" {
  run python3 "$CHECK" "$F"
  [ "$status" -eq 0 ]
}

@test "duplicate domain fails" {
  sed -i 's/b\.lan/a.lan/' "$F"
  run python3 "$CHECK" "$F"
  [ "$status" -eq 1 ]
  [[ "$output" == *"duplicate"* ]]
}

@test "IP outside the LAN fails" {
  sed -i 's/192.168.15.241/10.0.0.1/' "$F"
  run python3 "$CHECK" "$F"
  [ "$status" -eq 1 ]
  [[ "$output" == *"outside"* ]]
}

@test "IP in the DHCP pool fails" {
  sed -i 's/192.168.15.241/192.168.15.50/' "$F"
  run python3 "$CHECK" "$F"
  [ "$status" -eq 1 ]
  [[ "$output" == *"DHCP pool"* ]]
}

@test "invalid IP fails" {
  sed -i 's/192.168.15.241/192.168.15.300/' "$F"
  run python3 "$CHECK" "$F"
  [ "$status" -eq 1 ]
  [[ "$output" == *"invalid IP"* ]]
}

@test "domain outside .lan.thalespm.me fails" {
  sed -i 's/b\.lan\.thalespm\.me/b.example.com/' "$F"
  run python3 "$CHECK" "$F"
  [ "$status" -eq 1 ]
  [[ "$output" == *"ending in"* ]]
}

@test "a split-horizon public name passes" {
  sed -i 's/b\.lan\.thalespm\.me/n8n.thalespm.me/' "$F"
  run python3 "$CHECK" "$F"
  [ "$status" -eq 0 ]
}

@test "a public name not in the split-horizon list fails" {
  sed -i 's/b\.lan\.thalespm\.me/b.thalespm.me/' "$F"
  run python3 "$CHECK" "$F"
  [ "$status" -eq 1 ]
  [[ "$output" == *"SPLIT_HORIZON"* ]]
}

@test "unsorted entries inside a banner fail" {
  sed -i 's/a\.lan/c.lan/' "$F"
  run python3 "$CHECK" "$F"
  [ "$status" -eq 1 ]
  [[ "$output" == *"alphabetical"* ]]
}

@test "extra key in a record fails" {
  sed -i 's/^    ip: 192.168.15.215$/    ip: 192.168.15.215\n    ttl: 60/' "$F"
  run python3 "$CHECK" "$F"
  [ "$status" -eq 1 ]
  [[ "$output" == *"exactly"* ]]
}

@test "invalid YAML fails" {
  echo "records: [" > "$F"
  run python3 "$CHECK" "$F"
  [ "$status" -eq 1 ]
}
