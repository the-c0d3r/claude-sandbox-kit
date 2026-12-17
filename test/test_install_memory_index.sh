#!/usr/bin/env bash
# Layer 2: install.sh creates the memory index when it's missing, keeps an
# existing one, and git ignores memory files. Runs against a throwaway copy of
# the repo's files.
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib/harness.sh"

HOME_DIR="$(fresh_home)"
TMP_REPO="$(mktemp -d)"
trap 'rm -rf "$HOME_DIR" "$TMP_REPO"' EXIT

fail=0
MEMORY="files/home/.claude/memory"
cp "$REPO/install.sh" "$REPO/.gitignore" "$TMP_REPO/"
mkdir -p "$TMP_REPO/$MEMORY" "$TMP_REPO/skills"
touch "$TMP_REPO/$MEMORY/.gitkeep"

HOME="$HOME_DIR" bash "$TMP_REPO/install.sh" --yes > /dev/null
assert_file_content "$HOME_DIR/.claude/memory/MEMORY.md" "# Memory Index" "index created and readable through the link" || fail=1

printf 'my memory\n' > "$TMP_REPO/$MEMORY/MEMORY.md"
HOME="$HOME_DIR" bash "$TMP_REPO/install.sh" --yes > /dev/null
assert_file_content "$TMP_REPO/$MEMORY/MEMORY.md" "my memory" "existing index kept on re-run" || fail=1

git -C "$TMP_REPO" init -q
if ! git -C "$TMP_REPO" check-ignore -q "$MEMORY/MEMORY.md"; then
  echo "FAIL: memory index is not gitignored"
  fail=1
fi
if git -C "$TMP_REPO" check-ignore -q "$MEMORY/.gitkeep"; then
  echo "FAIL: memory/.gitkeep is gitignored, so a clone would have no memory/ folder"
  fail=1
fi

exit "$fail"
