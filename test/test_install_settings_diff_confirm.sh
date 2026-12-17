#!/usr/bin/env bash
# Layer 2: the template ships no settings.json, so install leaves the user's
# alone. One tracked in a private copy is gated: --yes overwrites
# non-interactively, and a declined/non-interactive prompt leaves the user's
# file untouched without crashing the script.
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib/harness.sh"

TMP_REPO="$(mktemp -d)"
HOME_DIR_NONE="$(fresh_home)"
HOME_DIR_YES="$(fresh_home)"
HOME_DIR_NO="$(fresh_home)"
trap 'rm -rf "$TMP_REPO" "$HOME_DIR_NONE" "$HOME_DIR_YES" "$HOME_DIR_NO"' EXIT

fail=0
SRC="$TMP_REPO/files/home/.claude"
cp "$REPO/install.sh" "$REPO/.gitignore" "$TMP_REPO/"
mkdir -p "$SRC/memory" "$TMP_REPO/skills"
printf 'base\n' > "$SRC/CLAUDE.md"
for h in "$HOME_DIR_NONE" "$HOME_DIR_YES" "$HOME_DIR_NO"; do
  mkdir -p "$h/.claude"
  printf '{"custom": true}\n' > "$h/.claude/settings.json"
done

# Case 1: no settings.json in the repo -- the user's is untouched, even with --yes.
HOME="$HOME_DIR_NONE" bash "$TMP_REPO/install.sh" --yes > /dev/null
assert_not_symlink "$HOME_DIR_NONE/.claude/settings.json" "settings.json not replaced when the repo has none" || fail=1
assert_file_content "$HOME_DIR_NONE/.claude/settings.json" '{"custom": true}' "settings.json unchanged when the repo has none" || fail=1

printf '{"mine": true}\n' > "$SRC/settings.json"
git -C "$TMP_REPO" init -q
if ! git -C "$TMP_REPO" check-ignore -q files/home/.claude/settings.json; then
  echo "FAIL: settings.json is not gitignored"
  fail=1
fi

# Case 2: --yes bypasses the prompt and overwrites.
HOME="$HOME_DIR_YES" bash "$TMP_REPO/install.sh" --yes > /dev/null
assert_symlink_to "$HOME_DIR_YES/.claude/settings.json" "$SRC/settings.json" "--yes overwrites settings.json" || fail=1

# Case 3: no --yes, stdin closed (non-interactive decline) -- must not crash,
# must leave settings.json as it was, and must still process the other paths.
run_exit=0
HOME="$HOME_DIR_NO" bash "$TMP_REPO/install.sh" < /dev/null > /dev/null || run_exit=$?
if [ "$run_exit" -ne 0 ]; then
  echo "FAIL: install.sh crashed ($run_exit) on non-interactive settings.json decline"
  fail=1
fi
assert_not_symlink "$HOME_DIR_NO/.claude/settings.json" "declined settings.json stays a real file" || fail=1
assert_file_content "$HOME_DIR_NO/.claude/settings.json" '{"custom": true}' "declined settings.json content unchanged" || fail=1
assert_symlink_to "$HOME_DIR_NO/.claude/CLAUDE.md" "$SRC/CLAUDE.md" "other paths still installed despite decline" || fail=1

exit "$fail"
