#!/usr/bin/env bash
# Layer 1: the template ignores personal files, and the setup commands from the
# README ("Set up your private copy") make a private copy track them. Runs the
# README's own commands in a throwaway repo.
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib/harness.sh"

TMP_REPO="$(mktemp -d)"
trap 'rm -rf "$TMP_REPO"' EXIT
cd "$TMP_REPO" || exit 1

fail=0
CLAUDE=files/home/.claude
PERSONAL=("$CLAUDE/rules/mine.md" "$CLAUDE/memory/MEMORY.md" skills/mine/SKILL.md)
NEVER=(skills/synced/x/SKILL.md skills/.trash/x skills/.DS_Store "$CLAUDE/rules/.DS_Store")

git init -q
cp "$REPO/.gitignore" .
for f in "${PERSONAL[@]}" "${NEVER[@]}"; do
  mkdir -p "$(dirname "$f")"
  touch "$f"
done

for f in "${PERSONAL[@]}" "${NEVER[@]}"; do
  git check-ignore -q "$f" || { echo "FAIL: template doesn't ignore $f"; fail=1; }
done
if git check-ignore -q skills/.gitkeep; then
  echo "FAIL: skills/.gitkeep is gitignored"
  fail=1
fi

setup="$(grep -E "^printf .*\.gitignore$" "$REPO/README.md")"
[ -n "$setup" ] || { echo "FAIL: setup commands not found in README"; fail=1; }
eval "$setup"

for f in "${PERSONAL[@]}"; do
  if git check-ignore -q "$f"; then echo "FAIL: private copy ignores $f"; fail=1; fi
done
for f in "${NEVER[@]}"; do
  git check-ignore -q "$f" || { echo "FAIL: private copy doesn't ignore $f"; fail=1; }
done

exit "$fail"
