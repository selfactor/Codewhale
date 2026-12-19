#!/usr/bin/env bash

# Crates published for each stui release, in dependency order.
release_crates=(
  stui-build-support
  stui-mcp
  stui-paths
  stui-app-server-protocol
  stui-protocol
  stui-ratatui
  stui-sanitize
  stui-release
  stui-secrets
  stui-state
  stui-workflow
  stui-workflow-py
  stui-execpolicy
  stui-tools
  stui-error-taxonomy
  stui-config
  stui-agent-contract
  stui-cloud-facts
  # Path+version dependency of cli/tui — must publish before those crates.
  stui-telemetry
  stui-lane
  stui-core
  # Shared command shapes depend on protocol, never on core/runtime services.
  stui-command-contract
  stui-commands
  # TUI support crates added in 0.9.13: localization (i18n), models (catalog
  # facade), palette (design tokens). Their Engine, host and TUI consumers
  # publish after core/config/build-support and these prerequisites.
  stui-localization
  stui-models
  stui-palette
  # Scoped memory store; tui's native memory backend. No workspace deps.
  stui-memory
  # Shared helpers used by runtime, snapshot, plugins, skills, lsp, tui and
  # dependencies, so it must publish before all of them.
  stui-util
  stui-hooks
  # Headless runtime split out of the TUI (docs/design/TUI_DECONSTRUCTION.md).
  # Depends on config, core, memory, models and util; the published tui depends
  # on it, so it publishes after those and before tui.
  stui-runtime
  stui-net
  stui-notify
  stui-account-cli
  stui-sandbox
  stui-dependencies
  stui-snapshot
  stui-lsp
  stui-repl
  stui-skill-install
  stui-plugins
  stui-skills
  stui-tui-kit
  stui-engine
  stui-app-server
  stui-tui
  stui-cli
)

crate_index_path() {
  local name="$1"
  case ${#name} in
    1) echo "1/${name}" ;;
    2) echo "2/${name}" ;;
    3) echo "3/${name:0:1}/${name}" ;;
    *) echo "${name:0:2}/${name:2:2}/${name}" ;;
  esac
}

crate_index_has() {
  local body
  body="$(curl -fsSL -A "Stui release (https://github.com/selfactor/stui)" \
    "https://index.crates.io/$(crate_index_path "$1")" 2>/dev/null)" || return 1
  grep -qF "\"vers\":\"$2\"" <<<"${body}"
}

crates_io_retry_after() {
  python3 -c '
import email.utils, re, sys
match = re.search(r"try again after (\w{3}, \d{1,2} \w{3} \d{4} \d{2}:\d{2}:\d{2} GMT)", sys.stdin.read())
if not match:
    sys.exit(1)
try:
    print(int(email.utils.parsedate_to_datetime(match.group(1)).timestamp()))
except (TypeError, ValueError):
    sys.exit(1)
'
}
