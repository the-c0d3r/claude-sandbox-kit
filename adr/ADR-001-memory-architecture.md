# ADR-001: Layered Instructions and Memory

## Status

Accepted. ADR-008 split layer 1 into a template-owned `CLAUDE.md` and the user's own `rules/`.

## Context

Instructions for Claude Code used to live in one hand-written `CLAUDE.md` and in memory files Claude wrote itself. Two problems followed:

- **Duplication and drift.** The same rule existed in both places, and editing one copy had no effect on the other.
- **No split between "always relevant" and "sometimes relevant".** An instruction was either always loaded, which costs more as the file grows, or in a memory file Claude might not read.

## Decision

Three layers, split by how Claude Code loads them:

1. **Instructions** (`~/.claude/CLAUDE.md` and `~/.claude/rules/*.md`): human-authored, loaded in full in every session. For instructions that are universal and stable.
2. **Skills** (`~/.claude/skills/*/SKILL.md`): only the name and description load at startup; the body loads when Claude judges that the task matches. For conventions tied to a kind of task or file type.
3. **Memory** (`~/.claude/memory/`, and Claude Code's auto memory per project): written by Claude. The index `MEMORY.md` loads at startup; topic files load when referenced. For narrow, evolving rules.

A rule lives in one layer only. When it could go in two, prefer a skill over instructions if it has a clear trigger, which keeps the always-loaded layer small.

## Alternatives Considered

- **One `CLAUDE.md` with everything.** Rejected: everything loads in every session, and Claude Code's documentation notes that adherence drops as the file grows.
- **Path-scoped rules (`paths:` frontmatter in `rules/*.md`) for file-type conventions.** Rejected in favour of skills: at the time, such rules loaded regardless of `paths:`, and were injected on Read but not on Write (anthropics/claude-code #16299, #22170, #23478). Revisit if fixed, since path matching is deterministic. Rules without `paths:` are unaffected.
- **Keeping stable patterns in memory.** Rejected: topic files aren't guaranteed to be read in every session.

## Consequences

- Skills cost little until used, and memory topic files nothing until referenced.
- Skill triggering is the model's judgement. A vague `description` is the most likely reason a skill never fires; name concrete trigger phrases or file types.
- Promoting a stable memory into `rules/` is manual.

## References

- https://code.claude.com/docs/en/memory
- https://code.claude.com/docs/en/skills
