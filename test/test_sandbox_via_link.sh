#!/usr/bin/env bash
# Layer 2: run through a symlink (as ~/.local/bin/sandbox), sandbox.sh still
# finds this repo: the sandbox it creates uses the repo as its --kit. sbx is
# stubbed: it lists no sandboxes and logs, then fails, the create.
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib/harness.sh"

HOME_DIR="$(fresh_home)"
trap 'rm -rf "$HOME_DIR"' EXIT

fail=0
mkdir -p "$HOME_DIR/bin" "$HOME_DIR/project" "$HOME_DIR/stub"
ln -s "$REPO/sandbox.sh" "$HOME_DIR/bin/sandbox"
cat > "$HOME_DIR/stub/sbx" <<EOF
#!/bin/sh
case "\$1" in
  ls) echo '[]' ;;
  create) echo "\$*" > "$HOME_DIR/create.log"; exit 1 ;;
  *) exit 1 ;;
esac
EOF
chmod +x "$HOME_DIR/stub/sbx"

HOME="$HOME_DIR" PATH="$HOME_DIR/stub:$PATH" \
  "$HOME_DIR/bin/sandbox" "$HOME_DIR/project" > /dev/null 2>&1

if ! grep -q -- "--kit $REPO " "$HOME_DIR/create.log" 2>/dev/null; then
  echo "FAIL: sbx create did not get --kit $REPO; got: $(cat "$HOME_DIR/create.log" 2>/dev/null)"
  fail=1
fi

exit "$fail"
