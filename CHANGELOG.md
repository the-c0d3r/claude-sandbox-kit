# Changelog

Versions follow [Semantic Versioning](https://semver.org/); the current one is in `VERSION`. Each release is tagged `v<version>`.

## 0.1.0 - 2026-12-18

First numbered release. Changes before it are in the git history.

### Added

- `sandbox` command: `install.sh` links `~/.local/bin/sandbox` to `sandbox.sh` (backing up anything there) and notes when `~/.local/bin` isn't on `PATH`; `uninstall.sh` removes the link.
- `bench-startup.sh`: times sandbox creation and `sandbox.sh` on a new, a stopped and a running sandbox, per sbx call.
- Tests: `test_sandbox_sbx.sh` runs `sandbox.sh` with the real sbx and checks the result inside the sandbox (skipped without sbx); `test_sandbox_via_link.sh` checks the command works through its link.

### Changed

- `run-sandbox.sh` is renamed `sandbox.sh`. Re-run `./install.sh` to get the `sandbox` command.
- Starting an existing sandbox is faster: about 2.7s instead of 13.8s when stopped, 1.4s instead of 15.8s when running (median of 3 runs, sbx v0.48.0). MCP servers and plugins are re-applied only when `mcpServers`, `extraKnownMarketplaces` or `enabledPlugins` change, recorded in the sandbox's `~/.claude/.sandbox-addons.json`; config files go in with one `sbx cp` and one `sbx exec`.
- An MCP server or plugin removed inside a sandbox is no longer put back on the next start, only when those settings change.
