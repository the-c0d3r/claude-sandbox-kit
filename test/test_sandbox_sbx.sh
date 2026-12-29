#!/usr/bin/env bash
# Layer 3 (real sbx): sandbox.sh on a throwaway project, checked inside the
# sandbox, for a new sandbox, a running one with unchanged settings (add-ons
# skipped, edited config reverted) and a stopped one whose add-ons are stale.
# Runs a temporary copy of sandbox.sh and files/home/.claude/ with a probe hook
# added, and the host's ~/.claude/settings.json plus a hooks block as
# SANDBOX_SETTINGS, so no user file changes. SBX_TEST_HOOK_FIRE=1 also runs
# `claude -p` in the sandbox to see the hook fire (needs a logged-in sandbox,
# spends tokens). Skips if sbx isn't usable; takes about a minute.
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

REAL_SBX="$(command -v sbx || true)"
if [ -z "$REAL_SBX" ] || ! "$REAL_SBX" ls --json >/dev/null 2>&1; then
  echo "sbx not available - skipping"
  exit 0
fi

WORK="$(mktemp -d "${TMPDIR:-/tmp}/sbx-test.XXXXXX")"
PROJECT="$WORK/sbx-test-$$"
mkdir -p "$PROJECT" "$WORK/bin"
SANDBOX="claude-sbx-test-$$"
KEY="$(cd "$PROJECT" && env pwd -P)"
KEY="${KEY//[^A-Za-z0-9]/-}"
DATA_DIR="$HOME/.claude/projects/$KEY"
KIT="$WORK/kit"
HOME_SRC="$KIT/files/home/.claude"
MARKER=/tmp/hook-probe-marker
C=/home/agent/.claude

# The kit: sandbox.sh and spec.yaml, plus a copy of files/home/.claude/ (memory
# empty) with the probe hook.
mkdir -p "$HOME_SRC/hooks" "$HOME_SRC/memory"
cp "$REPO/sandbox.sh" "$REPO/spec.yaml" "$KIT/"
for entry in "$REPO/files/home/.claude"/* "$REPO/files/home/.claude"/.[!.]*; do
  case "$(basename "$entry")" in settings.json|memory|.DS_Store) continue ;; esac
  [ -e "$entry" ] && cp -R "$entry" "$HOME_SRC/"
done
echo "# Memory Index" > "$HOME_SRC/memory/MEMORY.md"
printf '%s\n' 'printf "%s\n" "$HOME" > '"$MARKER" > "$HOME_SRC/hooks/probe.sh"
MEMORY_DIR="$(cd "$HOME_SRC/memory" && env pwd -P)"

# Host settings plus a hook that runs the probe in the portable form.
HOST_SETTINGS="$HOME/.claude/settings.json"
[ -f "$HOST_SETTINGS" ] || { HOST_SETTINGS="$WORK/empty.json"; echo '{}' > "$HOST_SETTINGS"; }
SETTINGS="$WORK/settings.json"
jq --arg cmd 'bash "$HOME/.claude/hooks/probe.sh"' \
  '.hooks = {UserPromptSubmit: [{hooks: [{type: "command", command: $cmd}]}]}' \
  "$HOST_SETTINGS" > "$SETTINGS"
export SANDBOX_SETTINGS="$SETTINGS"

cleanup() {
  "$REAL_SBX" rm --force "$SANDBOX" >/dev/null 2>&1 || true
  rm -rf "$WORK" "$DATA_DIR"
}
trap cleanup EXIT

cp "$REPO/test/lib/sbx-shim.sh" "$WORK/bin/sbx"
chmod +x "$WORK/bin/sbx"
export REAL_SBX

fail=0
check() {  # check MESSAGE COMMAND...
  local msg="$1"
  shift
  "$@" >/dev/null 2>&1 || { echo "FAIL: $msg"; fail=1; }
}
in_sbx() { "$REAL_SBX" exec "$SANDBOX" sh -c "$1"; }

# run_kit LOG: runs sandbox.sh through the shim, logging sbx calls to LOG.
run_kit() {
  SBX_SHIM_LOG="$WORK/$1" PATH="$WORK/bin:$PATH" \
    "$KIT/sandbox.sh" "$PROJECT" > "$WORK/$1.out" 2>&1 \
    || { echo "FAIL: sandbox.sh ($1) exited non-zero:"; cat "$WORK/$1.out"; exit 1; }
}

addons_applied() {
  local name plugin
  for name in $(jq -r '.mcpServers // {} | keys[]' "$SETTINGS"); do
    check "MCP server $name registered" "$REAL_SBX" exec "$SANDBOX" claude mcp get "$name"
  done
  local installed
  installed="$("$REAL_SBX" exec "$SANDBOX" claude plugin list --json | jq -r '.[].id')"
  for plugin in $(jq -r '.enabledPlugins // {} | to_entries[] | select(.value) | .key' "$SETTINGS"); do
    check "plugin $plugin installed" grep -qx "$plugin" <<< "$installed"
  done
  check "add-ons marker matches host settings" test \
    "$(in_sbx "cat $C/.sandbox-addons.json")" = \
    "$(jq -c '{mcpServers, extraKnownMarketplaces, enabledPlugins}' "$SETTINGS")"
}

config_applied() {
  local entry
  for entry in "$HOME_SRC"/* "$HOME_SRC"/.[!.]*; do
    case "$(basename "$entry")" in settings.json|memory|.DS_Store) continue ;; esac
    [ -e "$entry" ] || continue
    # Same files and contents, .DS_Store aside.
    check "$(basename "$entry") matches the host ($1)" test \
      "$(cd "$(dirname "$entry")" && find "$(basename "$entry")" -type f ! -name .DS_Store -exec cksum {} + | sort)" = \
      "$(in_sbx "cd $C && find '$(basename "$entry")' -type f -exec cksum {} + | sort")"
  done
  check "copied config is owned by the agent ($1)" \
    test -z "$(in_sbx "find $C/CLAUDE.md $C/rules $C/hooks $C/settings.json ! -user \$(id -un) 2>/dev/null")"
  check "memory links to its mount ($1)" test "$(in_sbx "readlink $C/memory")" = "$MEMORY_DIR"
  check "MEMORY.md readable through the link ($1)" in_sbx "test -r $C/memory/MEMORY.md"
  check "project data links to its mount ($1)" test "$(in_sbx "readlink $C/projects/$KEY")" = "$(cd "$DATA_DIR" && env pwd -P)"
  check "uvx shim present ($1)" in_sbx "command -v uvx"
  check "staging folder removed ($1)" in_sbx "! ls -d /tmp/sandbox-kit.*"

  local merged
  merged="$("$REAL_SBX" exec "$SANDBOX" cat "$C/settings.json")"
  check "settings: host keys merged in ($1)" jq -e --argjson host "$(jq -c . "$SETTINGS")" \
    '. as $s | $host | del(.permissions) | keys | all(. as $k | $s | has($k))' <<< "$merged"
  # sbx writes "hooks": null; the merge must replace it with the host's block.
  check "settings: host hooks merged in ($1)" jq -e --argjson host "$(jq -c .hooks "$SETTINGS")" \
    '.hooks == $host' <<< "$merged"
  check "hook script runs with bash ($1)" test \
    "$(in_sbx "rm -f $MARKER; bash $C/hooks/probe.sh; cat $MARKER")" = /home/agent
  check "settings: mounts in additionalDirectories ($1)" jq -e --arg m "$MEMORY_DIR" --arg d "$(cd "$DATA_DIR" && env pwd -P)" \
    '.permissions.additionalDirectories | index($m) and index($d)' <<< "$merged"
  check "settings: read block removed ($1)" jq -e \
    '.permissions | has("blockReadsOutsideWorkingDirectories") | not' <<< "$merged"
  check "settings: sbx's bypass mode kept ($1)" jq -e \
    '.permissions.defaultMode == "bypassPermissions"' <<< "$merged"
}

addon_calls() { grep -cE 'claude (mcp|plugin) ' "$WORK/$1" || true; }

# 1. New sandbox.
run_kit new.log
config_applied new
addons_applied
if [ -n "${SBX_TEST_HOOK_FIRE:-}" ]; then
  in_sbx "rm -f $MARKER"
  "$REAL_SBX" exec "$SANDBOX" claude -p "Reply with ok." >/dev/null 2>&1
  check "hook fired and \$HOME expanded" test "$(in_sbx "cat $MARKER")" = /home/agent
fi

# 2. Running, settings unchanged: add-ons skipped, sandbox-side edits reverted.
in_sbx "echo edited >> $C/CLAUDE.md && rm -rf $C/rules"
run_kit running.log
config_applied running
check "unchanged add-ons skipped" test "$(addon_calls running.log)" = 0

# 3. Stopped, add-ons marker stale: re-applied.
in_sbx "echo '{}' > $C/.sandbox-addons.json"
"$REAL_SBX" stop "$SANDBOX" >/dev/null
run_kit stopped.log
config_applied stopped
addons_applied
if [ "$(jq '[.mcpServers, .enabledPlugins] | map(length) | add' "$SETTINGS")" != 0 ]; then
  check "stale add-ons re-applied" test "$(addon_calls stopped.log)" != 0
fi

exit "$fail"
