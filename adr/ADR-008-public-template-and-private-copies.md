# ADR-008: Public Template and Private Copies

## Status

Accepted. Replaces the subtree + `@import` design of the earlier `spec/SPEC-public-template.md`, and ADR-005 (testing that design), which was removed.

## Context

The setup is published as a public template that others (and the author) use to keep their own Claude Code config in git. The earlier design pulled the template into a personal repo as a git subtree and had the personal `CLAUDE.md` import the template's with a relative `@import`. That needed a path that fails silently when wrong, a `skills -> template/skills` symlink chain through the sbx skills store, and subtree commands for every update.

## Decision

- **Two repos.** The public template holds scripts, `spec.yaml`, docs and tests. Each user's private copy is a clone of it with `upstream` (the template, push disabled) and `origin` (private). Updates: `git pull upstream main`.
- **Ownership split.** The template owns scripts, kit manifest, docs, tests and the base `files/home/.claude/CLAUDE.md`; users don't edit them. Users own everything else in `files/home/.claude/`, `skills/` and `projects/`; the template ships none of them, so pulls don't conflict.
- **Personal instructions live in `files/home/.claude/rules/*.md`** (amended 2026-12-17; before, users owned and edited `CLAUDE.md`). Claude Code loads them in every session without an import. They are gitignored in the template. Loading through the `~/.claude/rules` symlink was tested with Claude Code 2.1.351.
- **No `settings.json` ships** (amended 2026-12-17; before, a starter did). `run-sandbox.sh` merges the host's `~/.claude/settings.json` over sbx's defaults, so an existing file works without merging. The starter held only memory read access, which sandboxes get from `run-sandbox.sh`, and the official marketplace, which no shipped plugin used. A private copy can track its own.
- **No memory index ships** (amended 2026-12-17; before, an empty one did). `memory/*` is gitignored and `install.sh` creates `MEMORY.md`, so personal memory can't be committed to the template by accident.
- **Personal folders are ignored in the template and tracked in private copies.** The root `.gitignore` excludes `rules/*`, `memory/*` and `skills/*`; a private copy adds a nested `.gitignore` with `!*` in each. `git add -f` was rejected: a file later added to a force-added skill stays ignored without notice.
- **Linking is data-driven.** `install.sh` links every entry of `files/home/.claude/` (plus `skills/`, `projects/`); `uninstall.sh` removes every `~/.claude/` link into the repo; `run-sandbox.sh` copies every entry except `settings.json` (merged) and `memory/` (mounted).
- **Template work happens in a separate clone of the template**, never moved out of a private copy.
- **Fresh history** for the public repo, built from template-owned files only.

## Alternatives Considered

- **Subtree + `@import`** (above). Rejected for the fragile import path, the symlink chain and the update ceremony; keeping users' instructions in `rules/` gives conflict-free pulls without them.
- **Git submodule.** Empty `template/` until an explicit init step, which breaks kit injection.
- **Plugin distribution.** Plugins can't carry `CLAUDE.md`.
- **`.example` files.** Manual merge on every update.

## Consequences

- The base `CLAUDE.md` can be improved through `git pull`. It must stay short and neutral: Claude Code defines no precedence between it and `rules/`.
- A private copy that skips the nested `.gitignore` step doesn't back up its rules, memory or skills.
- Adding config (e.g. `agents/`) needs no script change.
- Everything in the host's settings reaches sandboxes, including secrets under `env` and hooks that assume host paths.
- A sandbox whose project is a private copy can edit the files the host's `~/.claude` links into, including `settings.json` and `hooks/`. Review `git diff files/home/.claude/` before host sessions that follow such work.
- A user who edits a template-owned file takes on merge conflicts for it.

## References

- `spec/SPEC-public-template.md`
- ADR-007
