# claude-sandbox-kit

[![License: MIT](https://img.shields.io/github/license/the-c0d3r/claude-sandbox-kit)](LICENSE)
[![Latest tag](https://img.shields.io/github/v/tag/the-c0d3r/claude-sandbox-kit)](CHANGELOG.md)
[![Last commit](https://img.shields.io/github/last-commit/the-c0d3r/claude-sandbox-kit)](https://github.com/the-c0d3r/claude-sandbox-kit/commits/master)
[![Docker Sandboxes: sbx v0.50+](https://img.shields.io/badge/sbx-v0.50%2B-blue)](https://docs.docker.com/ai/sandboxes/)

![A Git repo feeds your host and, through copies and live mounts, a Docker Sandbox](docs/sandbox-kit.png)

**Keep your Claude Code setup consistent across your host and [Docker Sandboxes](https://docs.docker.com/ai/sandboxes/) (`sbx`).** This kit puts your configuration in Git and applies it whenever you start a sandbox with `sandbox`.

It shares your instructions, skills, settings, memory, and project session history with sandboxes. Some files are copied at startup; others are mounted live. Your configuration stays on the host and can be backed up, reviewed, and rolled back with Git.

## What you get

- **The same Claude everywhere.** Your instructions, skills, memory, settings, plugins and MCP servers are applied to every Claude sandbox each time you start it with `sandbox`. Without this, a new sandbox starts with sbx's defaults.
- **Nothing lost when a sandbox is deleted.** Memory, skills and session transcripts are written straight to the host. You can list and resume a sandbox's sessions there with `claude --resume`.
- **Host config copied in one way.** Instructions, settings and hooks are copied into sandboxes, so an agent running in bypass mode can't write your host's `~/.claude`. If the sandbox's project is your private copy, it can still edit the repo files that `~/.claude` links to; see [Hooks](docs/guide.md#hooks). Memory and skills are writable from sandboxes; review those changes with git.
- **History and rollback.** Your config is in git: see what changed, revert it, or clone it to set up another machine.
- **Updates without merge conflicts.** Your files are separate from the template's, so you can pull improvements into your private copy.
- **Reversible install.** `install.sh` backs up whatever it replaces, and `uninstall.sh` restores it.

## What is shared and how

```mermaid
flowchart LR
    subgraph Host
        H["~/.claude/<br/>symlinks"]
    end
    subgraph Repo["Your private repo"]
        C["CLAUDE.md, rules/, hooks/,<br/>settings.json"]
        L["memory/, skills/,<br/>projects/&lt;key&gt;/"]
    end
    subgraph Sandbox
        SC["~/.claude/<br/>copies + merged settings.json"]
        SL["memory, skills, projects/&lt;key&gt;<br/>mounted read-write"]
    end
    H -->|links to| C
    H -->|links to| L
    C -->|"copied on every run (one way)"| SC
    L <-->|"live both ways"| SL
```

| What | Shared how |
|---|---|
| Project memory + transcripts | `~/.claude/projects/<key>/` mounted and linked; live both ways; sandbox sessions show in `claude --resume` on the host |
| Personal memory | `files/home/.claude/memory/` mounted and linked; live both ways |
| Skills | `skills/` is the sbx skills store, mounted read-write; live both ways |
| `CLAUDE.md` and the rest of `files/home/.claude/` | Copied in on every run; a sandbox can't write the host's `~/.claude`, but can edit this repo when it is the project (see [Hooks](docs/guide.md#hooks)) |
| `~/.claude/settings.json` | Merged over sbx's defaults on every run, if you have one |
| MCP servers, plugins | `mcpServers`, `extraKnownMarketplaces`, `enabledPlugins` in `settings.json`, installed on the first run and whenever those settings change |

Details: [spec](spec/SPEC-sandbox-kit.md), [ADR-007](adr/ADR-007-shared-skills-and-project-memory.md).

## Quick start

Requires `jq`, Git and, for sandboxes, Docker Sandboxes (`sbx`) v0.50 or later.

### 1. Make a private copy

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

The template ignores personal files so they can't be published by accident. Your private copy should save them, so turn that off there, once:

```bash
printf '!*\n.DS_Store\n' | tee files/home/.claude/rules/.gitignore > files/home/.claude/memory/.gitignore
printf '!*\n.DS_Store\n/synced/\n/.trash/\n' > skills/.gitignore
git add files/home/.claude/rules files/home/.claude/memory skills
git commit -m "Track personal files"
```

### 2. Install

```bash
./install.sh    # from the repo root
```

It links this repo's config into `~/.claude/`, points the sbx skills store at `skills/`, and links `~/.local/bin/sandbox` to `sandbox.sh`. Anything it replaces is moved to a timestamped backup first, and re-running is safe. If `sandbox` isn't found afterwards, add `~/.local/bin` to your `PATH`.

### 3. Run a sandbox

From a project root:

```bash
sandbox
```

It creates the sandbox if there isn't one (`--kit` this repo, `--skills=readwrite`, personal memory and the project's `~/.claude/projects/<key>/` as extra workspaces), applies the config, and attaches.

```mermaid
flowchart TD
    A["sandbox (from the project root)"] --> B{"Sandbox exists?"}
    B -->|no| C["sbx create --kit, --skills=readwrite,<br/>memory + project data mounts"]
    B -->|yes| D
    C --> D["Copy config, merge settings.json"]
    D --> E{"MCP servers or plugins<br/>settings changed?"}
    E -->|yes| F["Register servers, install plugins"]
    E -->|no| G
    F --> G["sbx run: attach"]
```

Other agents: `sandbox --agent codex` (any agent `sbx create --help` lists). They get the shared skills store (at `~/.agents/skills` for Codex) and nothing else from this repo. Each agent has its own sandbox per project (`codex-<folder>`).

### Undo

```bash
./uninstall.sh   # removes the links install made and restores the backups
```

## More

- [Guide](docs/guide.md): install details, updating from the template, rules, settings, skills, memory, MCP servers and [hooks](docs/guide.md#hooks)
- [Sandbox kit spec](spec/SPEC-sandbox-kit.md): kit layout, how each piece reaches a sandbox, procedures, tests
- [Public template spec](spec/SPEC-public-template.md): how the template and private copies fit together
- [ADR-001](adr/ADR-001-memory-architecture.md): why the layered memory model was chosen
- [ADR-002](adr/ADR-002-sandbox-config-delivery.md): how config first reached sandboxes (sbx kit)
- [ADR-007](adr/ADR-007-shared-skills-and-project-memory.md): live sharing of skills, memory and transcripts
- [ADR-008](adr/ADR-008-public-template-and-private-copies.md): template + private copy model

## License

MIT. See [LICENSE](LICENSE).
