#!/usr/bin/env bash
# Reverses install.sh (spec/SPEC-sandbox-kit.md §5). Removes every entry of
# ~/.claude/, the sbx skills store and ~/.local/bin/sandbox that is a symlink
# pointing into this repo — a file the user
# created after install, or a symlink elsewhere, is left alone. Restores the
# most recent backup for each removed path, if one exists.
set -euo pipefail
shopt -s nullglob dotglob
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CLAUDE_DIR="$HOME/.claude"

removed=()
restored=()
left_absent=()

# Most recent backup of $1 (path relative to a backup root), or empty.
latest_backup() {
  local b found=""
  for b in "$CLAUDE_DIR"/.claude-config-backup-*; do
    [ -e "$b/$1" ] && found="$b/$1"
  done
  printf '%s' "$found"
}

# Same check as install.sh — keep in sync.
is_symlink_into_repo() {
  local dest="$1"
  [ -L "$dest" ] || return 1
  local target resolved
  target="$(readlink "$dest")"
  case "$target" in
    /*) resolved="$target" ;;
    *) resolved="$(cd "$(dirname "$dest")" && cd "$(dirname "$target")" 2>/dev/null && pwd)/$(basename "$target")" ;;
  esac
  [[ "$resolved" == "$REPO" || "$resolved" == "$REPO"/* ]]
}

# unlink_and_restore DEST LABEL BACKUP_NAME: removes DEST if it links into this
# repo and puts back the latest backup saved as BACKUP_NAME.
unlink_and_restore() {
  local dest="$1" label="$2" latest
  is_symlink_into_repo "$dest" || return 0
  rm "$dest"
  removed+=("$label")
  latest="$(latest_backup "$3")"
  if [ -n "$latest" ]; then
    mv "$latest" "$dest"
    restored+=("$label <- $latest")
  else
    left_absent+=("$label")
  fi
}

for dest in "$CLAUDE_DIR"/*; do
  unlink_and_restore "$dest" "$(basename "$dest")" "$(basename "$dest")"
done

# sbx skills store. Same lookup as install.sh — keep in sync.
STORE="$(sbx skills ls --json 2>/dev/null | jq -r '.store // empty' 2>/dev/null || true)"
[ -z "$STORE" ] || unlink_and_restore "$STORE" "sbx skills store" sbx-skills-store

# The sandbox command. Same path as install.sh — keep in sync.
unlink_and_restore "$HOME/.local/bin/sandbox" "sandbox command" local-bin-sandbox

echo
echo "Removed:     ${removed[*]:-none}"
echo "Restored:    ${restored[*]:-none}"
echo "Left absent: ${left_absent[*]:-none}"
