#!/usr/bin/env bats
load helper

CHECK="$REPO/scripts/checks/check-comments.py"

@test "the real repo passes" {
  run python3 "$CHECK"
  [ "$status" -eq 0 ]
}

@test "a 3-line block passes" {
  printf 'a: 1\n# one\n# two\n# three\nb: 2\n' > "$BATS_TEST_TMPDIR/ok.yaml"
  run python3 "$CHECK" "$BATS_TEST_TMPDIR/ok.yaml"
  [ "$status" -eq 0 ]
}

@test "a 4-line block in the body fails" {
  printf 'a: 1\n# 1\n# 2\n# 3\n# 4\nb: 2\n' > "$BATS_TEST_TMPDIR/bad.yaml"
  run python3 "$CHECK" "$BATS_TEST_TMPDIR/bad.yaml"
  [ "$status" -eq 1 ]
  [[ "$output" == *"4 lines"* ]]
}

@test "a long header not in the allowlist fails" {
  printf '#!/bin/sh\n# 1\n# 2\n# 3\n# 4\necho hi\n' > "$BATS_TEST_TMPDIR/new.sh"
  run python3 "$CHECK" "$BATS_TEST_TMPDIR/new.sh"
  [ "$status" -eq 1 ]
}

@test "a long ctmpl comment fails" {
  printf 'X=1\n{{- /* 1\n2\n3\n4 */ -}}\n' > "$BATS_TEST_TMPDIR/t.ctmpl"
  run python3 "$CHECK" "$BATS_TEST_TMPDIR/t.ctmpl"
  [ "$status" -eq 1 ]
}
