#!/usr/bin/env bash
# Layer 1 (static): fails on any real home path (/Users/<name>, /home/<name>
# other than the sandbox's /home/agent) in any file of the repo, docs
# included — everything here is public.
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO" || exit 1

# ERE, so BSD (macOS) and GNU grep both run it. A home path not preceded by a
# letter, digit or slash (that would make it part of a longer path).
PATTERN='(^|[^A-Za-z0-9/])/(Users|home)/[A-Za-z0-9_.-]+'

# A grep that can't run the pattern would find nothing and pass.
if ! printf 'see /%s/someone/x\n' Users | grep -qE "$PATTERN"; then
  echo "FAIL: grep can't run the check"
  exit 1
fi

fail=0
while IFS= read -r file; do
  [ -f "$file" ] || continue
  while IFS=: read -r line match; do
    case "$match" in */home/agent|*/home/agent.) continue ;; esac
    echo "hardcoded personal path in $file:$line -> $match"
    fail=1
  done < <(grep -InoE "$PATTERN" "$file")
done < <(git ls-files --cached --others --exclude-standard)

exit "$fail"
