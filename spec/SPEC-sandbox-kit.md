# SPEC: Sandbox Configuration Kit

Companion to ADR-002 and ADR-007. Specifies the file layout, how each piece of config reaches a sandbox, and operational procedures.

Requires sbx ≥ v0.50 (skills store, `sbx ls --json`) and `jq` on the host.

## 1. Goals

- G1: Any sandbox created by `sandbox.sh` gets the same `CLAUDE.md`, personal memory, settings, MCP servers, plugins and skills as the host, with no manual steps.
- G2: There is exactly one copy of each config file, in this repo.
- G3: Memory and transcripts written in a sandbox are on the host as soon as they are written — no export step.
- G4: A skill installed in any sandbox or on the host lands in the repo.

## 2. Repository layout

```
claude-sandbox-kit/
├── spec.yaml                  # Kit manifest (kind: mixin)
├── files/home/.claude/        # Kit payload, copied into sandbox ~/.claude/ at create
│   ├── CLAUDE.md              # Base instructions; imports memory/MEMORY.md
│   ├── rules/                 # User's own instructions, loaded every session (gitignored)
│   ├── settings.json          # Optional, user's own (gitignored); settings + MCP server and plugin lists
│   ├── memory/                # Personal memory (gitignored)
│   └── <anything else>        # e.g. agents/, commands/ — linked and copied like CLAUDE.md
├── skills/                    # Shared skills (host, sbx skills store, sandboxes; gitignored in the template)
│   ├── <name>/SKILL.md
│   ├── synced/                # claude.ai skills, written by Claude Code (gitignored)
│   └── .trash/                # (gitignored)
├── projects/                  # ~/.claude/projects: project memory + transcripts (gitignored)
├── install.sh / uninstall.sh  # Host symlinks, sbx skills store and sandbox command links (with backups) / reverse
├── sandbox.sh                 # The `sandbox` command: create / attach, applying host config each time
├── bench-startup.sh           # Times sandbox startup
├── VERSION, CHANGELOG.md      # Release version and changes
├── docs/guide.md              # User guide: private copy, install details, updating, configuring, hooks
├── test/                      # test/run.sh runs the suite
├── adr/                       # Architecture decision records
└── spec/                      # Specs
```

## 3. Kit manifest (`spec.yaml`)

```yaml
schemaVersion: "1"
kind: mixin
name: claude-sandbox-kit
displayName: Claude Sandbox Kit
description: Injects CLAUDE.md, skills, and settings into any Claude sandbox
```

`kind: mixin` extends the built-in `claude` agent. The kit only copies `files/home/.claude/` into the sandbox at create; everything else is done by `sandbox.sh`.

## 4. How each piece reaches a sandbox

| What | Host | Sandbox | Mechanism |
|---|---|---|---|
| `CLAUDE.md` and any other entry of `files/home/.claude/` (e.g. `rules/`, `agents/`) | `~/.claude/<entry>` → repo | `/home/agent/.claude/<entry>` (copy) | Kit at create; `sandbox.sh` re-copies on every attach |
| Personal memory | `~/.claude/memory/` → repo | `/home/agent/.claude/memory` → repo folder mounted at its host path (live, read-write) | Extra workspace at create; `sandbox.sh` symlinks it; loaded via `@~/.claude/memory/MEMORY.md` in `CLAUDE.md` |
| Project memory + transcripts | `~/.claude/projects/<key>/` → repo `projects/<key>/` | `/home/agent/.claude/projects/<key>` → that folder mounted at its host path (live, read-write) | Extra workspace at create; `sandbox.sh` symlinks the one entry (sbx keeps `~/.claude/projects` on its own disk) |
| `settings.json` | `~/.claude/settings.json` (a plain file, or a link into a private copy) | `/home/agent/.claude/settings.json` | `sandbox.sh` deep-merges the host file, if there is one, over sbx's defaults, without `blockReadsOutsideWorkingDirectories` |
| Hooks | `hooks` in `settings.json`; scripts in `~/.claude/hooks/` → repo | `hooks` in `/home/agent/.claude/settings.json`; scripts in `/home/agent/.claude/hooks/` (copy) | Registration through the `settings.json` merge, scripts through the `files/home/.claude/<entry>` copy; both reach a sandbox on the next `sandbox.sh` run |
| MCP servers | `mcpServers` in `settings.json` | `~/.claude.json` | `sandbox.sh` runs `claude mcp add --scope user` per entry |
| Plugins | `extraKnownMarketplaces` / `enabledPlugins` | `~/.claude/plugins/` | `sandbox.sh` adds marketplaces and installs plugins |
| Skills | `~/.claude/skills` → repo `skills/`; sbx store → repo `skills/` | `/home/agent/.claude/skills` (live, read-write) | sbx skills store, `--skills=readwrite` |

### What a sandbox can change

| Persists to the host (live) | Reverted on next attach | Sandbox-only until `sbx rm` |
|---|---|---|
| Project folder, project memory + transcripts, skills, personal memory | `CLAUDE.md` and the other copied entries; `settings.json` keys present in the host file; MCP servers and plugins listed there (re-added only when those settings change) | Other settings keys, extra MCP servers/plugins, installed packages, logins, files outside the mounts |

`<key>` is the project path with every non-alphanumeric character replaced by `-` — Claude Code's own scheme when run from the repo root (Claude Code keys memory on the git root, so run `sandbox.sh` from there); the sandbox sees the project at the same path, so it uses the same key. Sandbox sessions appear in `claude --resume` on the host; resuming one there runs it outside the sandbox.

`CLAUDE.md` and settings are copied host → sandbox only, so a sandbox cannot write the host's `~/.claude`. That does not make the host's instructions and hooks safe from it: hooks run unsandboxed on the host, and a sandbox whose project is the user's private copy has that repo read-write, with the host's `settings.json`, `rules/` and `hooks/` linked into it. Such a sandbox can change what the host runs or loads next. Review `git diff files/home/.claude/` before host sessions that follow sandbox work on the config repo. Personal memory is writable on purpose and is loaded by every host session — review it with git in a private copy that tracks it.

#### Writing a hook

Register it under `hooks` in the host's `settings.json`, with the script in `files/home/.claude/hooks/` (a new folder needs `install.sh` re-run on the host). Use `"command": "bash \"$HOME/.claude/hooks/<name>.sh\""`: `$HOME` is `/Users/<user>` on the host and `/home/agent` in a sandbox, and the `bash` prefix removes any dependence on the exec bit. Any tool the script calls must exist in both places (`jq` does: `sandbox.sh` needs it on the host and the sbx image has it). Sandboxes run in bypass mode, so a blocking hook is the only guard left in there.

Facts behind the mechanisms (tested 2026-10-30, sbx v0.50.1, Claude Code 2.1.306):

- sbx writes its own `settings.json` at create, replacing the kit's copy. It sets `permissions.defaultMode: bypassPermissions`, which the merge keeps.
- Claude Code does not read `mcpServers` from `settings.json`, and does not auto-install plugins from `enabledPlugins`.
- The sandbox image has `uv` but not `uvx`; `sandbox.sh` adds a `/usr/local/bin/uvx` shim (`exec uv tool run "$@"`).
- `claude plugin install` and `claude plugin marketplace add` exit 0 when already done; a marketplace declared only in `settings.json` is not enough to install from it. `claude mcp add-json` exits 1 if the server exists (tested 2026-11-02).
- A file placed with `sbx cp` is owned by the host uid (501), so the agent can't write it (tested 2026-11-02), nor delete it from sticky `/tmp`; `sandbox.sh` removes its `/tmp` staging path as root. `sbx cp` of a folder to a path that doesn't exist creates it with the folder's contents (no nesting); re-copies replace the sandbox's copy, deletions included (tested 2026-11-13).
- Claude Code does not load `~/.claude/memory/` on its own; the `@import` in `CLAUDE.md` does. Topic files are opened with the Read tool, which `blockReadsOutsideWorkingDirectories` blocks unless `permissions.additionalDirectories` includes `~/.claude/memory`. Skill folders are exempt.
- Everything `sandbox.sh` sets survives `sbx stop` / start; a second run is a no-op.
- A hook registered in the host's `settings.json` fires inside a sandbox: `claude -p` ran a `UserPromptSubmit` hook with `"command": "bash \"$HOME/.claude/hooks/probe.sh\""`, so `$HOME` expanded to `/home/agent` and the copied script ran (tested 2026-12-29 with `SBX_TEST_HOOK_FIRE=1 test/test_sandbox_sbx.sh`).
- The settings merge (`jq` `*`) merges objects but replaces arrays, so a host `hooks.<Event>` array would replace one written by sbx without warning. sbx writes `"hooks": null` today, so nothing is lost; the merge is left as it is (jq 1.8.1, 2026-12-29).
- Personal memory through the mounted workspace + symlink: the `@import` loads, the Read tool opens topic files (with `additionalDirectories`), and Claude's writes land on the host (tested 2026-10-31).
- `~/.claude/projects` in a sandbox is an sbx-owned disk (it can't be replaced); one `<key>` entry inside it can be a symlink. Transcripts and memory written through it land on the host; sbx's startup `chown -R agent:agent ~/.claude/projects` leaves the link and the host files' ownership alone (tested 2026-11-01).
- Reads through the links resolve to the mounted host paths, which `blockReadsOutsideWorkingDirectories` treats as outside the project (Bash reads prompted). `sandbox.sh` adds both host paths to the sandbox's `permissions.additionalDirectories`.
- `blockReadsOutsideWorkingDirectories` applies in every permission mode, bypass included, so in a sandbox it prompted for reads such as `/tmp`. `sandbox.sh` removes it from the sandbox's merged settings; the host keeps it. The sandbox itself is the isolation.
- `--skills` can only be set at create.

## 5. Host setup

```bash
bash ./install.sh   # from the repo root
```

Creates an empty `memory/MEMORY.md` if there is none, then the links below. Anything already at a destination (other than a link into this repo) is moved to `~/.claude/.claude-config-backup-<timestamp>/` first; already-linked paths are skipped; `projects/` is skipped until it exists (it is gitignored). If the repo has a `settings.json` (private copies only), an existing one is shown as a diff and replaced only on confirmation (`--yes` skips the prompt). `uninstall.sh` removes every link below that points into this repo and restores the latest backups. Install notes when `~/.local/bin` is not on `PATH`; it does not edit shell config.

| Link | → | Repo path |
|---|---|---|
| `~/.claude/<entry>`, for every top-level entry (dotfiles included, `.DS_Store` excluded) | → | `files/home/.claude/<entry>` |
| `~/.claude/skills` | → | `skills/` |
| `~/.claude/projects` | → | `projects/` |
| sbx skills store (path from `sbx skills ls --json`, `.store`; on macOS `~/Library/Application Support/com.docker.sandboxes/sandboxes/agent-skills`) | → | `skills/` |
| `~/.local/bin/sandbox` (backup: `local-bin-sandbox`) | → | `sandbox.sh` (which resolves the link to find the repo) |

A real sbx store is backed up as `<backup root>/sbx-skills-store`. If sbx is missing, not signed in, or has never run (the store's parent folder doesn't exist yet), the store link is skipped; run `install.sh` again after `sbx login`.

## 6. Scripts

All default to `pwd` as the project path. Run from the project root. Paths are canonicalized with `env pwd -P` (the external `pwd`: `/bin/pwd` on macOS, coreutils on NixOS, which has no `/bin/pwd`): macOS paths are case-insensitive, so `pwd` (and bash's builtin `pwd -P`) keep the typed case (`~/work/myproject`), while sbx stores the on-disk case (`MyProject`) and the sandbox's paths are case-sensitive.

### `sandbox [--agent NAME] [path]` (`sandbox.sh`)

`--agent` defaults to `claude`. For any other sbx agent (`codex`, `gemini`, …) only steps 1, 3 and 6 apply, and step 4 is `sbx create --name <agent>-<folder> --skills=readwrite <agent> <path>`: the agent gets the shared skills store (Codex: `~/.agents/skills`, tested 2026-11-01) and none of the Claude config. The sandbox name includes the agent, so a project can have one sandbox per agent.

1. Warns if the sbx skills store is not linked to the repo.
2. Works out the project's `<key>` and creates `~/.claude/projects/<key>/`.
3. Looks for the sandbox named `<agent>-<folder>` (sbx's default name; characters sbx rejects become `-`). Two projects with the same folder name share that name; sbx then refuses to create the second.
4. If none: `sbx create --name <agent>-<folder> --kit <repo> --skills=readwrite claude <path> <repo>/files/home/.claude/memory ~/.claude/projects/<key>` (both extra paths resolved to their real host paths) — mounted read-write at their host paths. Several sandboxes can share the personal memory mount.
5. Applies the host config (idempotent, every run): copies every entry of `files/home/.claude/` except `settings.json` and `memory/`, replacing what's in the sandbox (a sandbox must not write host config: it could add hooks that run unsandboxed on the host); symlinks `~/.claude/memory` and `~/.claude/projects/<key>` to their mounts, replacing whatever is there (if a mount is missing — a sandbox created before it was added — it warns and skips that link); merges `settings.json` on the host (sbx's copy from the sandbox, then `~/.claude/settings.json`, or the file named by `$SANDBOX_SETTINGS` (used by the tests), treated as `{}` if missing), adds both host paths to `additionalDirectories`, adds the `uvx` shim. Everything above is staged in one host folder, copied in with one `sbx cp` to `/tmp/sandbox-kit.<pid>` and applied by one `sbx exec -u root`, which copies each entry into `~/.claude`, `chown`s it to the agent (`sbx cp` keeps the host uid) and removes the staging folder. Then, only if `mcpServers`, `extraKnownMarketplaces` or `enabledPlugins` differ from what the sandbox's `~/.claude/.sandbox-addons.json` records (absent in a new sandbox): re-registers MCP servers (`claude mcp add-json`), adds marketplaces and installs plugins (both no-ops when already done), and records those settings there if every step succeeded. These steps take seconds each, mostly fetching marketplaces. An add-on removed inside the sandbox is not put back until those settings change or the marker file is deleted.
6. `sbx run --name <sandbox>`.

## 7. Operational procedures

### Adding a skill

Create `skills/<name>/SKILL.md` on the host or in any sandbox. It is live everywhere immediately (sandboxes in readonly mode see it on their next start).

### Editing `rules/` or `settings.json`, or adding to `files/home/.claude/`

Edit the repo file (for `settings.json`, the host's `~/.claude/settings.json`). A new entry (e.g. `agents/`) needs `install.sh` re-run on the host. The host sees it immediately; sandboxes get it on the next `sandbox.sh`. Personal memory edits (host or sandbox) are live everywhere.

### Adding an MCP server or plugin for sandboxes

Add it to `mcpServers` / `extraKnownMarketplaces` + `enabledPlugins` in `~/.claude/settings.json`. On the host, register MCP servers with `claude mcp add` separately — Claude Code ignores `mcpServers` in `settings.json`.

### Validating the kit

```bash
sbx kit validate .   # from the repo root
```

### Tests and startup benchmark

```bash
test/run.sh
```

Covers install/uninstall (in a throwaway `$HOME`, with `sbx` stubbed out), hardcoded personal paths, and `shellcheck` when installed. `test_sandbox_sbx.sh` runs a temporary copy of `sandbox.sh` with the real sbx on a throwaway project (about a minute, using your `~/.claude/settings.json` plus a probe hook, with no change to your files) and checks the result inside the sandbox; it skips when sbx isn't usable. `SBX_TEST_HOOK_FIRE=1 test/run.sh` also runs `claude -p` in the sandbox to see the hook fire; that needs a logged-in sandbox and spends tokens.

`./bench-startup.sh [--runs N]` times startup with a real sbx on a throwaway project: a plain `sbx create`, then `sandbox.sh` for a new, a stopped and a running sandbox, with time per sbx call. The attach (`sbx run`) needs a TTY and isn't timed. It removes the sandboxes it creates.

## 8. Known limitations and rules

- Never run `sbx skills import`: it replaces skills in the store completely, which is now the repo.
- Any readwrite sandbox can modify or delete repo skills; git is the undo.
- Sandboxes also sync claude.ai skills into `skills/synced/`. Unchanged files are not rewritten, so concurrent writes only happen when claude.ai skills change, and with identical content.
- Each machine has its own `<key>` folders (`-Users-…` on macOS, `-home-…` on NixOS), so the same project's memory isn't shared between machines — same as Claude Code without sandboxes.
- A sandbox created before the `<key>` mount keeps its project memory and transcripts inside; recreate it.
- sbx on Linux: Docker documents Ubuntu 24.04+ on x86-64 with KVM; NixOS is unlisted. The scripts avoid macOS-only paths, but have only been run on macOS.
- Entries removed from `files/home/.claude/` are not deleted from an existing sandbox.
- The first attach to a new sandbox asks once whether to make auto mode the default permission mode; answer "No, keep bypass permissions".
- Kits are experimental in Docker Sandboxes. Re-test after `sbx` upgrades.
