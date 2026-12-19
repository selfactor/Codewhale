# Rebrand: DeepSeek TUI → Selfactor TUI

> 阅读简体中文版：[zh_hans/REBRAND.md](zh_hans/REBRAND.md)。

Starting with **v0.8.41**, this project ships under a new name: `stui`.

This document explains what changed, what didn't, and how to migrate. None of the
DeepSeek provider integration changed — only the local CLI / TUI brand.

## TL;DR

```bash
# 1. Uninstall the old wrapper or binaries.
npm uninstall -g deepseek-tui      # or:
cargo uninstall deepseek-tui-cli 2>/dev/null || true
cargo uninstall deepseek-tui 2>/dev/null || true
                                    # Homebrew:
                                    # brew upgrade stui

# 2. Install under the new name.
npm install -g stui            # or:
cargo install stui-cli --locked
                                    # Homebrew:
                                    # brew tap Hmbown/deepseek-tui
                                    # brew install stui

# 3. Run with the new command.
stui doctor
stui
```

Your existing `~/.deepseek/config.toml`, `~/.deepseek/sessions/`,
`~/.deepseek/skills/`, `~/.deepseek/tasks/`, and `~/.deepseek/mcp.json` are
not deleted. New Selfactor TUI installs prefer `~/.stui/`, and legacy
`~/.deepseek/` state remains a read fallback while you migrate. Existing
`DEEPSEEK_*` environment variables continue to work.

## What got renamed

| Surface | Before | After |
|---|---|---|
| Installed commands | `deepseek` / `deepseek-tui` | `stui` / `codew` |
| npm wrapper package | `deepseek-tui` | `stui` |
| Crates.io crates | `deepseek-tui-cli` / `deepseek-tui` / `deepseek-*` | `stui-cli` / `stui-tui` / `stui-*` |
| Release assets | `deepseek-<platform>` / `deepseek-tui-<platform>` | `stui-<platform>` / `codew-<platform>`; `stui-tui-<platform>` remains a compatibility-only filename |
| Checksum manifest | `deepseek-artifacts-sha256.txt` | `stui-artifacts-sha256.txt` |

## What changed for local state

New installs write product-owned state under `~/.stui/`. Existing
`~/.deepseek/` config, sessions, skills, tasks, MCP config, memory, and notes
remain readable as legacy fallbacks while you migrate. Selfactor TUI never deletes
the legacy directory automatically.

## What did NOT change

Anything that targets the DeepSeek provider API stays exactly as it was:

- **Environment variables**: `DEEPSEEK_API_KEY`, `DEEPSEEK_BASE_URL`,
  `DEEPSEEK_MODEL`, `DEEPSEEK_PROVIDER`, `DEEPSEEK_PROFILE`,
  `DEEPSEEK_LOG_LEVEL`, plus the existing `DEEPSEEK_TUI_*` runtime knobs
  (`DEEPSEEK_TUI_BIN`, `DEEPSEEK_TUI_RELEASE_BASE_URL`, etc.). They're kept
  for backward compatibility; renaming them would break every shell rc on
  the planet.
- **`DEEPSEEK_YOLO`**: now deprecated, but still read as an alias of
  `STUI_YOLO` through 0.9.x so existing scripts keep working (when both
  are set, `STUI_YOLO` wins). It is removed in 0.10 (#5443); use
  `STUI_YOLO` in new scripts.
- **Model IDs**: `deepseek-v4-pro`, `deepseek-v4-flash`, and the legacy
  aliases `deepseek-chat` and `deepseek-reasoner`.
- **Hosts**: `api.deepseek.com` (global). The legacy typo host
  `api.deepseeki.com` is not an official DeepSeek endpoint and is no
  longer recognized in any URL heuristic; it is not offered as a
  fallback (#1079).
- **GitHub repository URL**: `https://github.com/selfactor/stui`.
  The old `Hmbown/DeepSeek-TUI` URL redirects there during the transition.
- **Homebrew tap and formula**: the formula is `stui`. The tap GitHub
  repo is still `Hmbown/homebrew-deepseek-tui` until it is renamed;
  `brew tap Hmbown/deepseek-tui && brew install stui` is the current
  path. The legacy `deepseek-tui` formula remains a deprecated alias for
  one overlap release.
- **Docker image**: `ghcr.io/selfactor/stui`.

## Deprecation shims (removed in v0.9.0)

To keep existing shell aliases, scripts, and CI working through the rename,
v0.8.41 and later v0.8.x releases shipped **deprecation shims**:

- A `deepseek` binary that prints a one-line warning to stderr and forwards
  argv to `stui`.
- A `deepseek-tui` binary that does the same for `stui-tui`.
- The legacy `deepseek-tui` npm package is deprecated and no longer receives
  new releases. Install the `stui` npm package instead.

These binary shims are removed in **v0.9.0**. DeepSeek provider support, model
IDs, `DEEPSEEK_*` environment variables, and legacy `~/.deepseek/` state
fallbacks remain supported.

A `deepseek` or `deepseek-tui` shim from those releases can still be on a
machine (its warning still names v0.9.0). `stui doctor --installs` lists
it with its owner's removal command, and `stui doctor --fix` moves stray
backup copies of it to the recovery folder.

## Migrating in practice

### npm

```bash
npm uninstall -g deepseek-tui
npm install -g stui
```

### Cargo

```bash
cargo uninstall deepseek-tui-cli 2>/dev/null || true
cargo uninstall deepseek-tui 2>/dev/null || true
cargo install stui-cli --locked
```

Or in a checkout:

```bash
cargo install --path crates/cli --locked --force
```

Cargo installs the canonical `stui` command. Release/npm/Homebrew
installers also provide the byte-identical `codew` short name; Cargo users can
add an optional `codew` symlink beside `stui`.

### Legacy `deepseek update`

Current v0.8.x compatibility binaries recognize when they are running under a
legacy `deepseek` or `deepseek-tui` filename. In that case, `deepseek update`
or `deepseek-tui update` downloads the canonical Selfactor TUI release assets and
installs them beside the legacy binary as `stui` and `stui-tui` when
the install directory is writable. That describes the historical v0.8
compatibility updater, not the current install surface; after upgrading, use
`stui` or `codew`.

If that update path cannot write to the install directory, use the npm, Cargo,
Homebrew, or manual reinstall commands above. The legacy npm package
`deepseek-tui` remains deprecated and is not republished; npm users should move
to `npm install -g stui`.

### Homebrew

**Historical migration state as of v0.9.13 (published 2026-09-14):** The
formula is `stui`. New installs:

```bash
brew tap Hmbown/deepseek-tui
brew install stui
brew upgrade stui
```

The tap GitHub repo is still `Hmbown/homebrew-deepseek-tui` until it is
renamed to `Hmbown/homebrew-stui` (then `brew tap selfactor/stui`
works; the old tap name keeps working through GitHub's redirect). The
legacy `deepseek-tui` formula remains a deprecated alias for this overlap
release so existing `brew upgrade deepseek-tui` crontabs keep working.

**Remaining rollout:**

1. Rename the tap repo to `Hmbown/homebrew-stui` when adding
   `HOMEBREW_TAP_PAT`, then tell Stuibot.
2. After one more minor release, remove the `deepseek-tui` alias.

### Manual / GitHub Releases

`v0.8.41` through `v0.8.x` Releases attached the canonical `stui-*` /
`stui-tui-*` assets (plus `codew-*` from v0.8.66 onward) and
compatibility-only `deepseek-*` / `deepseek-tui-*` shim assets. Starting in
v0.9.0, Releases attach the current `stui-*` / `codew-*` assets, the
`stui-artifacts-sha256.txt` checksum manifest, and byte-identical
`stui-tui-*` compatibility filenames required by legacy update clients.
Those compatibility filenames are not a third installed command. Install or
update through `stui` before moving to v0.9.0.

### Sessions, skills, and manual workspaces

Renaming the binary does not require starting over:

- **Config**: on first launch, Selfactor TUI copies `~/.deepseek/config.toml` to
  `~/.stui/config.toml` if the Selfactor TUI file does not already exist.
  It never overwrites a newer Selfactor TUI config. You can inspect the active path
  with `stui doctor`.
- **Sessions and tasks**: managed state is read from `~/.stui/...` when
  present, with `~/.deepseek/...` used as the legacy fallback when only the old
  directory exists. Existing saved sessions still appear in `stui sessions`
  and the TUI resume picker.
- **Skills**: Selfactor TUI discovers workspace skills first, then global skills,
  including both `~/.stui/skills` and legacy `~/.deepseek/skills`. Existing
  skill directories with `SKILL.md` do not need to be rewritten.
- **MCP config**: the default path is `~/.stui/mcp.json`. If that file is
  absent, Selfactor TUI still reads legacy `~/.deepseek/mcp.json`. To use a custom
  MCP config file, set `mcp_config_path` in `config.toml` or
  `DEEPSEEK_MCP_CONFIG`.
- **Manual binary installs**: keep the two current command files together on
  your `PATH`: `stui` and `codew`. On Windows, the
  recommended user-local location is `%LOCALAPPDATA%\Programs\Stui\bin`.
  On Unix-like systems, any user-writable `PATH` directory is fine as long as
  both commands are present. Do not install a compatibility-only
  `stui-tui-*` release filename as a third command.
- **Specified work directories**: running `stui` from a project directory,
  or launching it with a specific workspace path, does not move project files.
  Selfactor TUI reads `<workspace>/.stui/config.toml` first and falls back to
  legacy `<workspace>/.deepseek/config.toml` when the new path is absent.

If both `~/.stui/...` and `~/.deepseek/...` copies exist, the Selfactor TUI
path wins. Keep the legacy directory until you have confirmed `stui
doctor`, `stui sessions`, and your expected skills all show the same state.

### If sessions appear missing after an upgrade

Run `stui doctor` before copying or deleting anything. Doctor compares
top-level session JSON **filenames and filesystem metadata only** between
`~/.deepseek/sessions/` and `~/.stui/sessions/`. It does not read chat
contents, traverse `checkpoints/`, or modify either directory. The JSON form
exposes the same result at `legacy_state.session_recovery`.

If doctor lists recoverable filenames:

1. Back up both session directories (if present) and close other Selfactor TUI
   processes.
2. Run `stui sessions`. This invokes the existing additive migration,
   which creates only missing destination files, never overwrites a file that
   already exists under `~/.stui/sessions/`, skips checkpoint internals,
   and leaves every legacy original in place.
3. Rerun `stui doctor`, then confirm the sessions appear with `stui
   sessions`. If any filenames remain listed, keep both backups and report the
   listed source/destination filenames without sharing chat contents.

An explicit `STUI_HOME` intentionally isolates that home and disables the
ambient `~/.deepseek` fallback. Doctor will not inspect the ambient legacy home
in that mode. To diagnose the default home without changing the isolated one,
use a separate shell with `STUI_HOME` unset and rerun `stui doctor`.

## Why the name change

Selfactor TUI is a shorter, terminal-friendlier handle for the same terminal
coding agent and the longer-term product direction: an agentic terminal for
open source and open-weight coding models, with DeepSeek — the provider the
project started with — remaining first-class alongside every other provider. The project name,
command names, package names, release assets, Docker image, and CNB mirror move
to Selfactor TUI; the official DeepSeek provider, model IDs, env vars, and
`~/.deepseek/` config surface remain first-class.

## Reporting issues with the rename

If your install broke during the migration, please open an issue at
<https://github.com/selfactor/stui/issues> and include:

- The output of `stui --version` (or `deepseek --version` if you're
  still on the shim).
- Which install path you used (npm, cargo, brew, manual).
- The exact command you ran and the full error output.

We'll prioritize migration regressions.
