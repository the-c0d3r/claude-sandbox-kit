# SPEC: Public Template & Private Copies

Companion to ADR-008. Specifies how the public template and each user's private copy fit together, what install/uninstall do, and how the template is kept free of personal data.

## 1. Goals / non-goals

**Goals**

- G1: Anyone with Claude Code (optionally also `sbx`) can clone the template and install it without clobbering an existing `~/.claude/`.
- G2: A user keeps their own instructions, memory, settings and skills in git and pulls template updates without merge conflicts.
- G3: No personal paths, usernames or account-specific config ship in the template; every script self-locates from its own path.
- G4: Install is reversible — uninstall restores the pre-install state.
- G5: The repo carries an open-source license (MIT).

**Non-goals**

- Hosting mechanics (CI, releases).
- Making the sandbox kit (`spec.yaml`, `sandbox.sh`) optional: it is a core feature.

## 2. Two repos

| Repo | Visibility | Contents |
|---|---|---|
| Template | Public | Scripts, `spec.yaml`, docs, tests |
| Private copy | Private (hosted or local) | Template files + everything personal |

A private copy is a clone of the template with two remotes:

```bash
git remote rename origin upstream
git remote set-url --push upstream DISABLED   # pushes to the template fail
git remote add origin <private repo URL>
```

Template updates: `git pull upstream master`, merged (`pull.rebase false`): a private copy has its own pushed commits, which a rebase would rewrite. Template changes are made in a separate clone of the template, never moved out of a private copy, so personal files can't leak with them.

## 3. Ownership

What keeps `git pull upstream` conflict-free:

| Owner | Files | Rule |
|---|---|---|
| Template | `files/home/.claude/CLAUDE.md`, scripts, `spec.yaml`, `adr/`, `spec/`, `docs/`, `test/`, `README.md`, `LICENSE`, `.gitignore` | Users don't edit them |
| User | Everything else in `files/home/.claude/` (`rules/`, `settings.json`, `memory/`, …), `skills/`, `projects/` | The template ships none of these, only `.gitkeep` files for the folders |

`CLAUDE.md` is a short, neutral base that imports `memory/MEMORY.md`. Users' own instructions go in `rules/*.md`, which Claude Code loads in every session without an import. `.gitignore` excludes `rules/*`, `memory/*`, `skills/*` (except each `.gitkeep`) and `settings.json`. A private copy adds a `.gitignore` containing `!*` inside each of the three folders, which overrides the root file there; the template never ships those files, so pulls don't conflict. `settings.json` is tracked with one `git add -f`.

What a fresh clone has in the user's place:

| Path | Content |
|---|---|
| `files/home/.claude/rules/` | Empty (`.gitkeep`, so the first install links it) |
| `files/home/.claude/memory/` | Empty (`.gitkeep`); `install.sh` creates the index `MEMORY.md` |
| `skills/` | Empty |

No `settings.json` ships: `sandbox.sh` reads the host's `~/.claude/settings.json`. A private copy can track one in `files/home/.claude/`.

## 4. Install / uninstall

`install.sh` (idempotent, self-locating, run from anywhere) first creates an empty `memory/MEMORY.md` if there is none. Managed paths are every top-level entry of `files/home/.claude/` (dotfiles included, `.DS_Store` excluded), plus `skills/` and `projects/` from the repo root. For each:

1. Source missing (`projects/` before Claude Code creates it): skip.
2. Destination already a symlink into this repo: skip.
3. `settings.json` is in the repo (private copies only) and exists at the destination: print a diff and replace it only on confirmation (`--yes` skips the prompt; no answer declines).
4. Destination exists (file, folder, or symlink elsewhere): move it to `~/.claude/.claude-config-backup-<timestamp>/<name>`.
5. Create the symlink.

It then points the sbx skills store at `skills/` the same way (backup name `sbx-skills-store`), skipping it while sbx is missing, signed out or has never run. It prints what was linked, backed up and skipped.

`uninstall.sh`:

1. For every entry of `~/.claude/` that is a symlink into this repo: remove it and restore the most recent backup of that name, or leave it absent if there is none. Anything else is never touched.
2. The same for the sbx skills store.

Because both scripts derive their paths from the folder, adding config (e.g. `agents/`) needs no script change.

## 5. Keeping personal data out

- Scripts compute `REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"`; docs use relative commands (`./install.sh`) and placeholders (`/Users/<user>`).
- `.gitignore` excludes `files/home/.claude/rules/*`, `files/home/.claude/memory/*`, `files/home/.claude/settings.json`, `skills/*` and `projects/`.
- `test/test_no_hardcoded_paths.sh` fails on any `/Users/<name>` or `/home/<name>` other than `/home/agent` (the sandbox user) in any file of the repo, docs included.

## 6. Testing

`test/run.sh` runs every `test/test_*.sh` (plain bash, so there is nothing to install):

1. Static: `test_no_hardcoded_paths.sh`; `test_shellcheck.sh` (skips if `shellcheck` isn't installed).
2. `install.sh` / `uninstall.sh` in a throwaway `$HOME`, with `sbx` stubbed so the machine's real skills store is never touched: fresh install, idempotent re-run, backup of an existing file, `settings.json` untouched when the repo has none, confirm/decline when it does, a new `files/home/.claude/` entry linked and removed, personal `rules/` files linked and gitignored, memory index created once and gitignored, the private copy's nested `.gitignore` files, uninstall leaving foreign files alone and restoring backups.

3. `sandbox.sh`: `test_sandbox_via_link.sh` runs it through a symlink with `sbx` stubbed; `test_sandbox_sbx.sh` runs it with the real sbx on a throwaway project (new, running and stopped sandbox) and checks config, mounts, settings, MCP servers and plugins inside the sandbox. It skips when sbx isn't usable.

## 7. Rejected alternatives

- **Template as a git subtree in the personal repo, with the personal `CLAUDE.md` importing the template's (`@../../../template/...`).** Avoids text merges of `CLAUDE.md`, but needs a relative import path that fails silently when wrong, a `skills -> template/skills` symlink chain through the sbx store, and subtree commands for every update. Replaced by the ownership split (§3): users' instructions live in `rules/`, which plain `git pull` never touches.
- **Importing a personal `CLAUDE.local.md` from `CLAUDE.md`.** Needs an import line, and the behaviour when the file is missing is undocumented. `rules/` loads without one and takes several files.
- **Git submodule.** `template/` stays empty until an explicit init step, which breaks kit injection at sandbox create.
- **The whole config as a Claude Code plugin.** Plugins can't carry `CLAUDE.md`, the main payload, and namespace skills.
- **`.example` files copied by hand.** Manual merge on every update.
