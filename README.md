# claude-sandbox-kit

A git-tracked Claude Code configuration (`CLAUDE.md`, settings, memory, skills) that is shared live with [Docker Sandboxes](https://docs.docker.com/ai/sandboxes/) (`sbx`). One copy of each file, in this repo: the host links to it, and every sandbox gets it on each run.

## What you get

- **The same Claude everywhere.** Your instructions, skills, memory, settings, plugins and MCP servers are applied to every Claude sandbox each time you start it with `sandbox`. Without this, a new sandbox starts with sbx's defaults.
- **Nothing lost when a sandbox is deleted.** Memory, skills and session transcripts are written straight to the host. You can list and resume a sandbox's sessions there with `claude --resume`.
- **Host config copied in one way.** Instructions, settings and hooks are copied into sandboxes, so an agent running in bypass mode can't write your host's `~/.claude`. If the sandbox's project is your private copy, it can still edit the repo files that `~/.claude` links to; see [Hooks](#hooks). Memory and skills are writable from sandboxes; review those changes with git.
- **History and rollback.** Your config is in git: see what changed, revert it, or clone it to set up another machine.
- **Updates without merge conflicts.** Your files are separate from the template's, so you can pull improvements into your private copy.
- **Reversible install.** `install.sh` backs up whatever it replaces, and `uninstall.sh` restores it.

## Repo structure

```
claude-sandbox-kit/        ← this directory IS the sbx kit
├── spec.yaml              # Kit manifest
├── files/home/.claude/    # Linked into ~/.claude/; copied into sandboxes
│   ├── CLAUDE.md          # Base instructions (template-owned); imports memory/MEMORY.md
│   ├── rules/             # Your own instructions, *.md (gitignored in the template)
│   ├── settings.json      # Optional, yours; not shipped (gitignored in the template)
│   └── memory/            # Personal memory (gitignored in the template)
├── skills/                # Shared with the host and every sandbox (gitignored in the template)
│   └── synced/            # claude.ai skills, written by Claude Code (never tracked)
├── projects/              # ~/.claude/projects: project memory + transcripts (gitignored)
├── install.sh             # Links ~/.claude entries, the sbx skills store and the sandbox command here (with backups)
├── uninstall.sh           # Reverses install.sh, restoring backups
├── sandbox.sh             # The `sandbox` command: create/re-attach a sandbox for a project, applying this config
├── bench-startup.sh       # Times sandbox startup
├── VERSION, CHANGELOG.md  # Release version and changes
├── test/                  # test/run.sh runs the suite
├── adr/                   # Architecture decision records
└── spec/                  # Specs
```

## Set up your private copy

Your instructions, memory and skills are personal, so keep them in a private copy and pull template updates into it:

```bash
git clone https://github.com/the-c0d3r/claude-sandbox-kit.git
cd claude-sandbox-kit
git remote rename origin upstream
git remote set-url --push upstream DISABLED   # never push personal files here
git remote add origin <your private repo URL>
git config pull.rebase false                  # template updates are merged in
git push -u origin master
```

The template ignores personal files, so they can't be published by accident. Your private copy should save them, so turn that off there, once:

```bash
printf '!*\n.DS_Store\n' | tee files/home/.claude/rules/.gitignore > files/home/.claude/memory/.gitignore
printf '!*\n.DS_Store\n/synced/\n/.trash/\n' > skills/.gitignore
git add files/home/.claude/rules files/home/.claude/memory skills
git commit -m "Track personal files"
```

After that, new rules, memories and skills show up in `git status` like any other file. To leave a skill out, e.g. one installed with `sbx skills add`, add `/<name>/` to `skills/.gitignore`.

The template owns `files/home/.claude/CLAUDE.md`; you own everything else in `files/home/.claude/`, and `skills/`. The template ships none of your files, so pulls don't conflict.

## Install

Requires `jq`; the sandbox parts need sbx ≥ v0.50.

```bash
./install.sh    # from the repo root
```

It links each entry of `files/home/.claude/` into `~/.claude/`, plus `~/.claude/skills` → `skills/` and `~/.claude/projects` → `projects/` (once it exists), points the sbx skills store at `skills/`, and links `~/.local/bin/sandbox` → `sandbox.sh`. Anything already there is moved to `~/.claude/.claude-config-backup-<timestamp>/` first. The template ships no `settings.json`, so yours stays as it is; if you track one in your private copy, install shows a diff and replaces the existing file only if you confirm (`--yes` skips the prompt). Re-running is safe.

It also creates an empty memory index, `files/home/.claude/memory/MEMORY.md`, if there isn't one, and tells you if `~/.local/bin` isn't on your `PATH`; add it in your shell config to run `sandbox` from anywhere.

`./uninstall.sh` removes every link into this repo that install made and restores the backups.

To add more config (e.g. `agents/`, `commands/`), put it in `files/home/.claude/` and re-run `./install.sh`.

## Update from the template

In your private copy:

```bash
git fetch upstream
git show upstream/master:CHANGELOG.md | less   # what changed, and steps a release needs
git pull upstream master   # merges the template's changes into yours
./install.sh               # links anything new the update added
test/run.sh                # optional: checks the result
git push                   # to your private origin
```

Template updates are merged, not rebased: your copy has its own commits, already pushed to `origin`, and a rebase would rewrite them. If `git pull` stops with "Need to specify how to reconcile divergent branches", your copy was set up without `pull.rebase false`; run `git config pull.rebase false` once and pull again.

If you edited `CLAUDE.md` and the update changes it too, the merge conflicts there. Take the template's version and move your lines into `rules/`:

```bash
git checkout --theirs files/home/.claude/CLAUDE.md
git add files/home/.claude/CLAUDE.md
git commit
```

## Sandboxes

From the project root:

```bash
sandbox
```

It creates the sandbox if there isn't one (`--kit` this repo, `--skills=readwrite`, personal memory and the project's `~/.claude/projects/<key>/` as extra workspaces), applies the config, and attaches.

| What | Shared how |
|---|---|
| Project memory + transcripts | `~/.claude/projects/<key>/` mounted and linked — live both ways; sandbox sessions show in `claude --resume` on the host |
| Personal memory | `files/home/.claude/memory/` mounted and linked — live both ways |
| Skills | `skills/` is the sbx skills store, mounted read-write — live both ways |
| `CLAUDE.md` and the rest of `files/home/.claude/` | Copied in on every run; a sandbox can't write the host's `~/.claude`, but can edit this repo when it is the project (see [Hooks](#hooks)) |
| `~/.claude/settings.json` | Merged over sbx's defaults on every run, if you have one |
| MCP servers, plugins | `mcpServers`, `extraKnownMarketplaces`, `enabledPlugins` in `settings.json`, installed on the first run and whenever those settings change |

Other agents: `sandbox --agent codex` (any agent `sbx create --help` lists). They get the shared skills store (at `~/.agents/skills` for Codex) and nothing else from this repo. Each agent has its own sandbox per project (`codex-<folder>`).

Details: `spec/SPEC-sandbox-kit.md`, `adr/ADR-007-shared-skills-and-project-memory.md`.

## Components

Where an instruction belongs:

| It is… | Put it in |
|---|---|
| Universal, stable and short | `rules/` |
| Tied to a kind of task or file type | A skill |
| Narrow, or likely to change | Memory (personal, or the project's) |

Keep each rule in one place. Why: `adr/ADR-001-memory-architecture.md`.

### CLAUDE.md

A short, neutral base, loaded in full at the start of every session. Template updates can change it, so put your own instructions in `rules/` instead of editing it.

### Your instructions (`files/home/.claude/rules/`)

Claude Code loads every `.md` file in `~/.claude/rules/` at the start of every session, in every project. Split them by topic, e.g. `working-style.md`, `engineering.md`.

Rules add to the base. Claude Code defines no precedence between the two; the base tells Claude to follow your rules on a conflict.

### Settings (`~/.claude/settings.json`)

The template ships none: sandboxes get the settings your host already uses. Everything in the file goes in, so check it for secrets under `env` and for hooks that use host paths (see [Hooks](#hooks)).

To keep it in git, copy it into your private copy, track it, and re-run install:

```bash
cp ~/.claude/settings.json files/home/.claude/
git add -f files/home/.claude/settings.json
./install.sh
```

If you turn on `permissions.blockReadsOutsideWorkingDirectories`, let Claude read its memory files on the host:

```json
"permissions": {
  "additionalDirectories": ["~/.claude/memory", "~/.claude/projects"]
}
```

### Hooks

Register hooks under `hooks` in `~/.claude/settings.json` and put their scripts in `files/home/.claude/hooks/` (re-run `./install.sh` once to link the new folder). Both apply on the host and in every sandbox; changes reach a sandbox on its next `sandbox` run. The template ships none.

```json
"hooks": {
  "PreToolUse": [
    { "matcher": "Bash", "hooks": [{ "type": "command", "command": "bash \"$HOME/.claude/hooks/guard.sh\"" }] }
  ]
}
```

- Write the command in this form. `$HOME` is `/Users/<user>` on the host and `/home/agent` in a sandbox, and the `bash` prefix means the script's exec bit doesn't matter.
- Every tool a script calls must exist on the host and in the sandbox image. `jq` does.
- Sandboxes run in bypass mode, so a blocking hook is the only guard left in there.
- Hooks run unsandboxed on the host. A sandbox can't write your `~/.claude`, but if its project is your private copy, it has that repo read-write, and the host's `settings.json` and `hooks/` link into it. Before a host session that follows sandbox work on the config repo, check `git diff files/home/.claude/`.

### Skills

The template ships none. Add one by creating `skills/<name>/SKILL.md` (with `name` and `description` frontmatter) on the host or in any sandbox, or install one with `sbx skills add <owner>/<repo> --skill <name>`. It's live everywhere immediately. Only the name and description load at startup; the body loads when the task matches.

### Personal memory (`files/home/.claude/memory/`)

Narrow, evolving patterns that don't yet belong in `rules/`. Claude Code doesn't load this folder on its own: `CLAUDE.md` imports `MEMORY.md` (the index), and topic files are read on demand (see Settings if reads outside the project are blocked).

Commit new memories in your private copy: until then they aren't backed up, and git can't undo a sandbox's changes to them.

### Project memory (`~/.claude/projects/<key>/memory/`)

Claude Code's auto memory, in its default location (the repo's `projects/`, gitignored). Shared live with the project's sandbox, together with the session transcripts.

### MCP servers

Claude Code ignores `mcpServers` in `settings.json`; `sandbox.sh` registers each entry in the sandbox with `claude mcp add`. On the host, register them with `claude mcp add` yourself. Example entry:

```json
"mcpServers": {
  "fetch": { "command": "uvx", "args": ["mcp-server-fetch"] }
}
```

## Tests

```bash
test/run.sh
```

Covers install/uninstall (in a throwaway `$HOME`, with `sbx` stubbed out), hardcoded personal paths, and `shellcheck` when installed. `test_sandbox_sbx.sh` runs a temporary copy of `sandbox.sh` with the real sbx on a throwaway project (about a minute, using your `~/.claude/settings.json` plus a probe hook, with no change to your files) and checks the result inside the sandbox; it skips when sbx isn't usable. `SBX_TEST_HOOK_FIRE=1 test/run.sh` also runs `claude -p` in the sandbox to see the hook fire; that needs a logged-in sandbox and spends tokens.

`./bench-startup.sh [--runs N]` times startup with a real sbx on a throwaway project: a plain `sbx create`, then `sandbox.sh` for a new, a stopped and a running sandbox, with time per sbx call. The attach (`sbx run`) needs a TTY and isn't timed. It removes the sandboxes it creates.

## Reference

- `adr/ADR-001-memory-architecture.md` — why the layered memory model was chosen
- `adr/ADR-002-sandbox-config-delivery.md` — how config first reached sandboxes (sbx kit)
- `adr/ADR-007-shared-skills-and-project-memory.md` — live sharing of skills, memory and transcripts
- `adr/ADR-008-public-template-and-private-copies.md` — template + private copy model
- `spec/SPEC-sandbox-kit.md` — kit layout, how each piece reaches a sandbox, procedures
- `spec/SPEC-public-template.md` — how the template and private copies fit together

## License

MIT — see `LICENSE`.
