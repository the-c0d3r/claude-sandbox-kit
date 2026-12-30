# Guide

Everything the README leaves out: setup details, updating, configuring Claude Code and hooks. Start with the [README](../README.md) for the install.

- [Your private copy](#your-private-copy)
- [Install details](#install-details)
- [Update from the template](#update-from-the-template)
- [Configure Claude Code](#configure-claude-code)
- [Hooks](#hooks)

## Your private copy

The template ignores personal files, so they can't be published by accident. Your private copy tracks them (the README's quick start turns that off once). After that, new rules, memories and skills show up in `git status` like any other file. To leave a skill out, e.g. one installed with `sbx skills add`, add `/<name>/` to `skills/.gitignore`.

The template owns `files/home/.claude/CLAUDE.md`; you own everything else in `files/home/.claude/`, and `skills/`. The template ships none of your files, so pulls don't conflict.

## Install details

`./install.sh` links each entry of `files/home/.claude/` into `~/.claude/`, plus `~/.claude/skills` → `skills/` and `~/.claude/projects` → `projects/` (once it exists), points the sbx skills store at `skills/`, and links `~/.local/bin/sandbox` → `sandbox.sh`. Anything already there is moved to `~/.claude/.claude-config-backup-<timestamp>/` first. The template ships no `settings.json`, so yours stays as it is; if you track one in your private copy, install shows a diff and replaces the existing file only if you confirm (`--yes` skips the prompt). Re-running is safe.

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

## Configure Claude Code

Where an instruction belongs:

| It is… | Put it in |
|---|---|
| Universal, stable and short | `rules/` |
| Tied to a kind of task or file type | A skill |
| Narrow, or likely to change | Memory (personal, or the project's) |

Keep each rule in one place. Why: [ADR-001](../adr/ADR-001-memory-architecture.md).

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

## Hooks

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

```mermaid
flowchart LR
    S["Sandbox<br/>(project = your private repo)"] -->|"read-write"| R["files/home/.claude/<br/>settings.json, hooks/"]
    R -->|"symlinked from"| H["Host ~/.claude/"]
    H -->|"next host session"| X["Hook runs unsandboxed"]
    G["git diff files/home/.claude/"] -.->|"review before"| X
```
