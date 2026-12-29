# ADR-002: Sandbox Configuration Delivery via sbx Kit

## Status

Accepted; amended by ADR-007 (skills via the sbx skills store, memory mounted, settings/MCP/plugins applied by `run-sandbox.sh`).

## Context

Each Docker Sandbox (`sbx`) starts with a fresh `~/.claude/` holding only generated settings: no instructions, skills or memory from the host.

## Decision

Structure this repo as an sbx kit: `spec.yaml` at the root declares a mixin, and `files/home/.claude/` holds the files to inject. `sbx create --kit <repo>` copies them into the sandbox's `~/.claude/`. `run-sandbox.sh` wraps this, and copies the files again on every attach, because the kit applies only at create.

The same folder is the source of the host's `~/.claude/` symlinks, so there is one copy of each file.

## Alternatives Considered

- **Mounting the host's `~/.claude/`.** Its entries are symlinks into this repo, which dangle inside the sandbox.
- **Mounting this repo and linking to it.** Needed a manual setup command in every new sandbox.
- **A SessionStart hook in `settings.json`.** sbx generates the sandbox's `settings.json` itself, so host hooks had no effect there. Since ADR-007 the host's `settings.json` is merged over it, so hooks do apply.

## Consequences

- No manual setup in a new sandbox.
- Files removed from `files/home/.claude/` stay in existing sandboxes until they are recreated.
- The path `files/home/.claude/` is unintuitive, but kits require it.
- Kits are experimental in Docker Sandboxes; `spec.yaml` may need updating when the format changes.

## References

- https://docs.docker.com/ai/sandboxes/customize/kit-reference/
- `spec/SPEC-sandbox-kit.md`
