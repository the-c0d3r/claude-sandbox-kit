#!/usr/bin/env bash
# Idempotent installer (spec/SPEC-sandbox-kit.md §5).
# Symlinks this repo's managed paths into ~/.claude/, the sbx skills store to
# skills/ and ~/.local/bin/sandbox to sandbox.sh, backing up whatever was there
# first. Safe to re-run —
# already-linked paths are skipped.
set -euo pipefail
shopt -s nullglob dotglob
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CLAUDE_DIR="$HOME/.claude"
YES=0
[ "${1:-}" = "--yes" ] && YES=1

# Claude Code skips the import of a missing index; start an empty one.
INDEX="$REPO/files/home/.claude/memory/MEMORY.md"
[ -e "$INDEX" ] || echo "# Memory Index" > "$INDEX"

# Every top-level entry of files/home/.claude/, plus skills/ and projects/ from
# the repo root (sbx copies files/home/.claude/ into new sandboxes, which must
# not get those two). projects/ is skipped until it exists.
MANAGED=()
for src in "$REPO/files/home/.claude"/*; do
  [ "$(basename "$src")" = .DS_Store ] || MANAGED+=("$src")
done
MANAGED+=("$REPO/skills" "$REPO/projects")

BACKUP_ROOT="$CLAUDE_DIR/.claude-config-backup-$(date +%Y%m%d%H%M%S)"
linked=()
backed_up=()
skipped=()

# Same check as uninstall.sh — keep in sync.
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

# link_with_backup DEST SRC LABEL BACKUP_NAME: moves whatever is at DEST into
# the backup root as BACKUP_NAME, then links DEST to SRC.
link_with_backup() {
  local dest="$1" src="$2" label="$3" backup_name="$4"
  if [ -e "$dest" ] || [ -L "$dest" ]; then
    mkdir -p "$BACKUP_ROOT"
    mv "$dest" "$BACKUP_ROOT/$backup_name"
    backed_up+=("$label -> $BACKUP_ROOT/$backup_name")
  fi
  ln -s "$src" "$dest"
  linked+=("$label")
}

mkdir -p "$CLAUDE_DIR"

for src in "${MANAGED[@]}"; do
  label="$(basename "$src")"
  dest="$CLAUDE_DIR/$label"

  if [ ! -e "$src" ]; then
    skipped+=("$label (not present in this repo)")
    continue
  fi

  if is_symlink_into_repo "$dest"; then
    skipped+=("$label (already linked)")
    continue
  fi

  if [ "$label" = "settings.json" ] && [ -e "$dest" ]; then
    echo "=== settings.json already exists at $dest — diff against this repo's version ==="
    diff -u "$dest" "$src" || true
    if [ "$YES" -ne 1 ]; then
      read -r -p "Overwrite $dest with the symlinked version? [y/N] " ans || ans=""
      if [[ ! "$ans" =~ ^[Yy]$ ]]; then
        skipped+=("settings.json (declined)")
        continue
      fi
    fi
  fi

  link_with_backup "$dest" "$src" "$label" "$label"
done

# sbx shares its skills store with sandboxes (sandbox.sh uses
# --skills=readwrite), so pointing it at skills/ makes skills installed in a
# sandbox land here. sbx reports the store's path, which differs per OS; its
# parent exists once sbx has run. Same lookup as uninstall.sh / sandbox.sh.
STORE="$(sbx skills ls --json 2>/dev/null | jq -r '.store // empty' 2>/dev/null || true)"
if [ -z "$STORE" ] || [ ! -d "$(dirname "$STORE")" ]; then
  skipped+=("sbx skills store (sbx not installed, not signed in, or never run — re-run after 'sbx login')")
elif is_symlink_into_repo "$STORE"; then
  skipped+=("sbx skills store (already linked)")
else
  link_with_backup "$STORE" "$REPO/skills" "sbx skills store" sbx-skills-store
fi

# The sandbox command. Same path as uninstall.sh — keep in sync.
BIN="$HOME/.local/bin/sandbox"
if is_symlink_into_repo "$BIN"; then
  skipped+=("sandbox command (already linked)")
else
  mkdir -p "$(dirname "$BIN")"
  link_with_backup "$BIN" "$REPO/sandbox.sh" "sandbox command" local-bin-sandbox
fi

echo
echo "Linked:    ${linked[*]:-none}"
echo "Backed up: ${backed_up[*]:-none}"
echo "Skipped:   ${skipped[*]:-none}"
if [ ${#backed_up[@]} -gt 0 ]; then
  echo "Backup root: $BACKUP_ROOT"
fi
case ":$PATH:" in
  *":$HOME/.local/bin:"*) ;;
  *) echo "Note: ~/.local/bin is not on your PATH; add it to run 'sandbox'." ;;
esac
exit 0
