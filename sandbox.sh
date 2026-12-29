#!/usr/bin/env bash
# Creates or re-attaches the sbx sandbox for a project and agent (default:
# claude), with the shared skills store. For Claude it also applies this repo's
# config on every run. Details: spec/SPEC-sandbox-kit.md §6.
#
# Usage: sandbox.sh [--agent NAME] [project-path]
set -euo pipefail
shopt -s nullglob dotglob

# Follows the ~/.local/bin/sandbox link install.sh makes.
REPO="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
HOME_SRC="$REPO/files/home/.claude"
SETTINGS="${SANDBOX_SETTINGS:-$HOME/.claude/settings.json}"   # optional; linked into the repo or not; the override is for tests
AGENT=claude
if [ "${1:-}" = "--agent" ]; then
  AGENT="${2:?--agent needs an agent name (see sbx create --help)}"
  shift 2
fi
PROJECT="${1:-$(pwd)}"

if [ ! -d "$PROJECT" ]; then
  echo "Error: project path does not exist: $PROJECT" >&2
  exit 1
fi

# Real path with on-disk case: macOS paths are case-insensitive, the sandbox's
# aren't. `env pwd -P` is the external pwd (NixOS has no /bin/pwd).
real_dir() { (cd "$1" && env pwd -P); }

PROJECT="$(real_dir "$PROJECT")"
SANDBOX="$AGENT-$(basename "$PROJECT")"   # sbx's default name
SANDBOX="${SANDBOX//[^A-Za-z0-9.-]/-}"

if [ "$AGENT" = claude ]; then
  MEMORY_DIR="$(real_dir "$HOME_SRC/memory")"
  # Claude Code's folder for the project's memory and transcripts; matches when
  # run from the repo root.
  KEY="${PROJECT//[^A-Za-z0-9]/-}"
  mkdir -p "$HOME/.claude/projects/$KEY"
  PROJECT_DATA="$(real_dir "$HOME/.claude/projects/$KEY")"
fi

# ── Claude config → sandbox ────────────────────────────────────────────────────

# In the sandbox, as root: replace each staged entry in ~/.claude with an
# agent-owned copy (sbx cp keeps the host uid, which the agent can't write to),
# remove the staging folder (root: it's in sticky /tmp), link the mounts, add
# the uvx shim, then print the add-on settings applied by the last run.
# shellcheck disable=SC2016  # expands inside the sandbox
SANDBOX_APPLY='
set -e
stage=$1 memory=$2 data=$3 key=$4
dir=/home/agent/.claude
owner=$(stat -c %u:%g /home/agent)
for src in "$stage"/* "$stage"/.[!.]*; do
  [ -e "$src" ] || continue
  dest=$dir/$(basename "$src")
  rm -rf "$dest"
  cp -R "$src" "$dest"
  chown -R "$owner" "$dest"
done
rm -rf "$stage"

# Point a path at a mounted host folder (extra workspaces are mounted at their
# host paths).
link_mount() {
  if [ ! -d "$1" ]; then
    echo "Warning: $1 is not mounted (sandbox created before it was); recreate it." >&2
    return
  fi
  [ "$(readlink "$2")" = "$1" ] || { rm -rf "$2" && ln -s "$1" "$2" && chown -h "$owner" "$2"; }
}
link_mount "$memory" "$dir/memory"
link_mount "$data" "$dir/projects/$key"

# The image ships uv but not uvx.
command -v uvx >/dev/null || {
  printf "#!/bin/sh\nexec uv tool run \"\$@\"\n" > /usr/local/bin/uvx
  chmod 755 /usr/local/bin/uvx
}

cat "$dir/.sandbox-addons.json" 2>/dev/null || true
'

apply_claude_config() {
  local tmp stage src applied addons ok=1
  tmp="$(mktemp -d)"
  # shellcheck disable=SC2064  # expand now: $tmp is local
  trap "rm -rf '$tmp'" EXIT
  stage="$tmp/stage"
  mkdir "$stage"

  if [ ! -f "$SETTINGS" ]; then
    SETTINGS="$tmp/empty.json"
    echo '{}' > "$SETTINGS"
  fi

  # One-way copies: a sandbox can't write the host's ~/.claude (it could add
  # hooks that run unsandboxed on the host). It can still edit this repo when
  # it is the project, which the host's config links into.
  for src in "$HOME_SRC"/*; do
    case "$(basename "$src")" in
      settings.json|memory) ;;  # merged below / mounted
      *) cp -R "$src" "$stage/" ;;
    esac
  done
  find "$stage" -name .DS_Store -delete

  # Host settings over sbx's own (objects merge, everything else is
  # replaced). The mounts count as inside the project. The read block is
  # dropped: it prompts even in bypass mode, and the sandbox is the isolation.
  sbx cp "$SANDBOX:/home/agent/.claude/settings.json" "$tmp/sandbox.json"
  jq -s --arg mem "$MEMORY_DIR" --arg data "$PROJECT_DATA" '
    (.[0] * .[1])
    | .permissions.additionalDirectories += [$mem, $data]
    | .permissions.additionalDirectories |= unique
    | del(.permissions.blockReadsOutsideWorkingDirectories)
  ' "$tmp/sandbox.json" "$SETTINGS" > "$stage/settings.json"

  local remote="/tmp/sandbox-kit.$$"
  sbx cp "$stage" "$SANDBOX:$remote"
  applied="$(sbx exec -u root "$SANDBOX" sh -c "$SANDBOX_APPLY" sh \
    "$remote" "$MEMORY_DIR" "$PROJECT_DATA" "$KEY")"

  # MCP servers and plugins take seconds each to apply: skip them when their
  # settings match what the last run applied.
  addons="$(jq -c '{mcpServers, extraKnownMarketplaces, enabledPlugins}' "$SETTINGS")"
  if [ "$applied" = "$addons" ]; then
    return
  fi

  # Claude Code ignores mcpServers in settings.json.
  for name in $(jq -r '.mcpServers // {} | keys[]' "$SETTINGS"); do
    sbx exec "$SANDBOX" claude mcp remove --scope user "$name" >/dev/null 2>&1 || true
    sbx exec "$SANDBOX" claude mcp add-json --scope user "$name" \
      "$(jq -c --arg n "$name" '.mcpServers[$n]' "$SETTINGS")" >/dev/null
  done

  # Plugins aren't auto-installed; both commands are no-ops when already done.
  for repo in $(jq -r '.extraKnownMarketplaces // {} | .[].source.repo' "$SETTINGS"); do
    sbx exec "$SANDBOX" claude plugin marketplace add "$repo" >/dev/null 2>&1 \
      || { echo "Warning: marketplace $repo: add failed" >&2; ok=0; }
  done
  for plugin in $(jq -r '.enabledPlugins // {} | to_entries[] | select(.value) | .key' "$SETTINGS"); do
    sbx exec "$SANDBOX" claude plugin install "$plugin" >/dev/null 2>&1 \
      || { echo "Warning: plugin $plugin: install failed" >&2; ok=0; }
  done

  # Recorded only on success, so a failed install is retried next run.
  if [ "$ok" = 1 ]; then
    # shellcheck disable=SC2016  # expands inside the sandbox
    sbx exec "$SANDBOX" sh -c 'printf "%s\n" "$1" > /home/agent/.claude/.sandbox-addons.json' \
      sh "$addons"
  fi
}

# ── Main ───────────────────────────────────────────────────────────────────────

# Same store lookup as install.sh / uninstall.sh — keep in sync.
STORE="$(sbx skills ls --json 2>/dev/null | jq -r '.store // empty' || true)"
if [ -z "$STORE" ] || [ "$(readlink "$STORE" 2>/dev/null)" != "$REPO/skills" ]; then
  echo "Warning: sbx skills store is not linked to $REPO/skills — run install.sh." >&2
fi

if sbx ls --json | jq -e --arg n "$SANDBOX" 'any(.[]; .name == $n)' >/dev/null; then
  echo "Found sandbox: $SANDBOX"
elif [ "$AGENT" = claude ]; then
  # The repo is the --kit: keep Finder's .DS_Store files out of what it copies.
  find "$REPO" -name .DS_Store -delete 2>/dev/null || true
  sbx create --name "$SANDBOX" --kit "$REPO" --skills=readwrite claude \
    "$PROJECT" "$MEMORY_DIR" "$PROJECT_DATA"
else
  sbx create --name "$SANDBOX" --skills=readwrite "$AGENT" "$PROJECT"
fi

if [ "$AGENT" = claude ]; then
  echo "Applying config to $SANDBOX"
  apply_claude_config
fi

sbx run --name "$SANDBOX"
