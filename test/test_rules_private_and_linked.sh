#!/usr/bin/env bash
# Layer 2: personal files in files/home/.claude/rules/ reach ~/.claude/rules/
# through install.sh, and git ignores them so they can't be committed to the
# template by accident. Runs against a throwaway copy of the repo's files.
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib/harness.sh"

HOME_DIR="$(fresh_home)"
TMP_REPO="$(mktemp -d)"
trap 'rm -rf "$HOME_DIR" "$TMP_REPO"' EXIT

fail=0
RULES="files/home/.claude/rules"
cp "$REPO/install.sh" "$REPO/.gitignore" "$TMP_REPO/"
mkdir -p "$TMP_REPO/$RULES" "$TMP_REPO/files/home/.claude/memory" "$TMP_REPO/skills"
touch "$TMP_REPO/$RULES/.gitkeep"
printf 'my rule\n' > "$TMP_REPO/$RULES/mine.md"

HOME="$HOME_DIR" bash "$TMP_REPO/install.sh" --yes > /dev/null
assert_symlink_to "$HOME_DIR/.claude/rules" "$TMP_REPO/$RULES" "rules/ linked" || fail=1
assert_file_content "$HOME_DIR/.claude/rules/mine.md" "my rule" "personal rule readable through the link" || fail=1

git -C "$TMP_REPO" init -q
if ! git -C "$TMP_REPO" check-ignore -q "$RULES/mine.md"; then
  echo "FAIL: personal rule is not gitignored"
  fail=1
fi
if git -C "$TMP_REPO" check-ignore -q "$RULES/.gitkeep"; then
  echo "FAIL: rules/.gitkeep is gitignored, so a clone would have no rules/ to link"
  fail=1
fi

exit "$fail"
