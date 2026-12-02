# shellcheck shell=bash disable=SC2034
# Shared setup: a scratch tree per test and the stubs first in PATH.
REPO="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"

setup_stubs() {
  export STUB_DIR="$BATS_TEST_TMPDIR/stub"
  mkdir -p "$STUB_DIR"
  : > "$STUB_DIR/calls"
  # Copied and made executable here: a Windows checkout can commit them
  # without the exec bit, and then the real curl would run instead.
  mkdir -p "$STUB_DIR/bin"
  cp "$BATS_TEST_DIRNAME"/stubs/* "$STUB_DIR/bin/"
  chmod +x "$STUB_DIR"/bin/*
  export PATH="$STUB_DIR/bin:$PATH"
}

# The passwords that broke the old scripts: JSON, sed, shell and cut syntax.
HOSTILE_PASSWORDS=(
  'p"q\r'
  'a/b&c\d'
  'x$HOME`id`y'
  'k=v=w'
)
