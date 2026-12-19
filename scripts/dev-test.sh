#!/bin/sh
# Map a workspace area or source path to the fastest cargo/nextest
# invocation for that area, and apply the portable cache topology so a
# new worktree actually gets isolated build-dir (+ sccache only when
# incremental is already off). Tests run under the shared temporary HOME
# boundary; compiler caches and toolchain homes remain persistent.
# A libtest run with an explicit filter refuses green when the filter
# matches zero tests (nextest already fails loud on empty selections).
#
# Usage:
#   scripts/dev-test.sh <area|path> [filter...]
#   scripts/dev-test.sh --list
#   scripts/dev-test.sh --status
#
# Examples:
#   scripts/dev-test.sh config
#   scripts/dev-test.sh command-contract elapsed::
#   scripts/dev-test.sh crates/command-contract/src/elapsed.rs
#
# Environment:
#   STUI_DEV_NEXTEST  auto|1|0  (default auto: use cargo-nextest when
#                          it is on PATH; 0 forces cargo test)
#   Cache knobs are documented in scripts/dev-cache.sh.
set -eu

repo_root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
cd "$repo_root"

# shellcheck source=scripts/dev-cache.sh
. "$repo_root/scripts/dev-cache.sh"

usage() {
  printf '%s\n' "usage: scripts/dev-test.sh <area|path> [filter...]" >&2
  printf '%s\n' "       scripts/dev-test.sh --list|--status|--self-check" >&2
  exit 2
}

list_areas() {
  cat <<'EOF'
area              command
----              -------
account-cli       cargo test -p stui-account-cli --lib --locked
agent-contract    cargo test -p stui-agent-contract --lib --locked
app-server        cargo test -p stui-app-server --lib --locked
build-support     cargo test -p stui-build-support --lib --locked
cli               cargo test -p stui-cli --lib --locked
command-contract  cargo test -p stui-command-contract --lib --locked
commands          cargo test -p stui-commands --lib --locked
config            cargo test -p stui-config --lib --locked
core              cargo test -p stui-core --lib --locked
engine            cargo test -p stui-engine --lib --locked
error-taxonomy    cargo test -p stui-error-taxonomy --lib --locked
execpolicy        cargo test -p stui-execpolicy --lib --locked
hooks             cargo test -p stui-hooks --lib --locked
lane              cargo test -p stui-lane --lib --locked
mcp               cargo test -p stui-mcp --lib --locked
models            cargo test -p stui-models --lib --locked
net               cargo test -p stui-net --lib --locked
notify            cargo test -p stui-notify --lib --locked
paths             cargo test -p stui-paths --lib --locked
portable-config cargo test -p stui-portable-config --lib --locked
portable-core-navigation cargo test -p stui-portable-core-navigation --lib --locked
protocol          cargo test -p stui-protocol --lib --locked
release           cargo test -p stui-release --lib --locked
runtime           cargo test -p stui-runtime --lib --locked
sanitize          cargo test -p stui-sanitize --lib --locked
secrets           cargo test -p stui-secrets --lib --locked
state             cargo test -p stui-state --lib --locked
telemetry         cargo test -p stui-telemetry --lib --locked
tools             cargo test -p stui-tools --lib --locked
tui               cargo test -p stui-tui --lib --locked
tui-kit           cargo test -p stui-tui-kit --lib --locked
skill-install     cargo test -p stui-skill-install --lib --locked
sandbox           cargo test -p stui-sandbox --lib --locked
palette           cargo test -p stui-palette --lib --locked
localization      cargo test -p stui-localization --lib --locked
memory            cargo test -p stui-memory --lib --locked
cloud-facts       cargo test -p stui-cloud-facts --lib --locked
app-server-protocolcargo test -p stui-app-server-protocol --lib --locked
skills            cargo test -p stui-skills --lib --locked
plugins           cargo test -p stui-plugins --lib --locked
util              cargo test -p stui-util --lib --locked
dependencies      cargo test -p stui-dependencies --lib --locked
snapshot          cargo test -p stui-snapshot --lib --locked
lsp               cargo test -p stui-lsp --lib --locked
repl              cargo test -p stui-repl --lib --locked
tui-integration   cargo test -p stui-tui --test integration --locked
tui-cucumber      cargo test -p stui-tui --test cucumber --locked
workflow          cargo test -p stui-workflow --lib --locked
workflow-py       cargo test -p stui-workflow-py --lib --locked
hosts             bash scripts/check-stui-rebrand.sh

path prefix                         area / extra filter
-----------                         -------------------
crates/<crate>/                     <crate>
crates/tui/src/tui/                 tui  tui::
crates/engine/src/tools/           engine  tools::
crates/engine/src/core/            engine  core::
crates/tui/src/commands/            tui  commands::
crates/tui/src/<file>.rs            tui  <file>::
crates/runtime/src/<file>.rs        runtime  <file>::
crates/tui/tests/integration/       tui-integration  <stem>
crates/tui/tests/cucumber/          tui-cucumber  <stem>
crates/tui/tests/                  tui-integration

When cargo-nextest is on PATH, the run stage is `cargo nextest run`
instead of `cargo test` (same binaries; process per test). Set
STUI_DEV_NEXTEST=0 to force libtest. New worktrees get an isolated
Cargo build-dir via scripts/dev-cache.sh; sccache wraps rustc only when
incremental is already off. Test HOME and config paths are isolated by
scripts/with-hermetic-test-home.sh. Do not use cargo test --workspace for a
single-area edit. --lib and --tests are disjoint; a green --lib run does
not cover crates/tui/tests/.
EOF
}

[ $# -ge 1 ] || usage

if [ "$1" = "--list" ] || [ "$1" = "-h" ] || [ "$1" = "--help" ]; then
  list_areas
  exit 0
fi

if [ "$1" = "--status" ] || [ "$1" = "--self-check" ]; then
  exec "$repo_root/scripts/dev-cache.sh" "$1"
fi

area=$1
shift

# Path form: map a source path onto an area, and invent a filter only when
# the caller did not already pass one.
if [ "$area" != plugins ] && [ -e "$area" ] || printf '%s' "$area" | grep -q /; then
  rel=${area#"$repo_root"/}
  rel=${rel#./}
  extra=
  case $rel in
    tests/portable-config/*|tests/portable-config)
      area=portable-config
      ;;
    tests/portable-core-navigation/*|tests/portable-core-navigation)
      area=portable-core-navigation
      ;;
    crates/command-contract/src/navigation.rs)
      area=command-contract
      ;;
    crates/tui/tests/cucumber|crates/tui/tests/cucumber/)
      area=tui-cucumber
      ;;
    crates/tui/tests/cucumber/*)
      area=tui-cucumber
      extra=$(basename "$rel" .rs)
      ;;
    crates/tui/tests|crates/tui/tests/|crates/tui/tests/integration|crates/tui/tests/integration/)
      area=tui-integration
      ;;
    crates/tui/tests/*)
      area=tui-integration
      extra=$(basename "$rel" .rs)
      ;;
    crates/tui/src/tui/*)
      area=tui
      extra=tui::
      ;;
    crates/engine/src/tools/*)
      area=engine
      extra=tools::
      ;;
    crates/engine/src/core/*)
      area=engine
      extra=core::
      ;;
    crates/tui/src/commands/*)
      area=tui
      extra=commands::
      ;;
    crates/tui/src/*)
      area=tui
      extra=$(basename "$rel" .rs)::
      ;;
    crates/tui/*|crates/tui)
      area=tui
      ;;
    crates/engine/src/*|crates/runtime/src/*|crates/commands/src/*|crates/command-contract/src/*)
      area=$(printf '%s' "$rel" | awk -F/ '{print $2}')
      extra=$(printf '%s' "${rel#crates/*/src/}" | awk -F/ '{print $1}')
      extra=${extra%.rs}::
      ;;
    crates/*)
      crate=$(printf '%s' "$rel" | awk -F/ '{print $2}')
      area=$crate
      ;;
    *)
      printf '%s\n' "dev-test: no area mapping for path: $area" >&2
      exit 2
      ;;
  esac
  case $extra in
    ''|main|main::|lib::|mod|mod::) extra= ;;
  esac
  if [ $# -eq 0 ] && [ -n "${extra:-}" ]; then
    set -- "$extra"
  fi
fi

pkg=
target=--lib
case $area in
  account-cli) pkg=stui-account-cli ;;
  agent-contract) pkg=stui-agent-contract ;;
  app-server) pkg=stui-app-server ;;
  build-support) pkg=stui-build-support ;;
  cli) pkg=stui-cli ;;
  command-contract) pkg=stui-command-contract ;;
  commands) pkg=stui-commands ;;
  config) pkg=stui-config ;;
  core) pkg=stui-core ;;
  engine) pkg=stui-engine ;;
  error-taxonomy) pkg=stui-error-taxonomy ;;
  execpolicy) pkg=stui-execpolicy ;;
  hooks) pkg=stui-hooks ;;
  lane) pkg=stui-lane ;;
  mcp) pkg=stui-mcp ;;
  models) pkg=stui-models ;;
  net) pkg=stui-net ;;
  notify) pkg=stui-notify ;;
  paths) pkg=stui-paths ;;
  portable-config) pkg=stui-portable-config ;;
  portable-core-navigation) pkg=stui-portable-core-navigation ;;
  protocol) pkg=stui-protocol ;;
  release) pkg=stui-release ;;
  runtime) pkg=stui-runtime ;;
  sanitize) pkg=stui-sanitize ;;
  secrets) pkg=stui-secrets ;;
  state) pkg=stui-state ;;
  telemetry) pkg=stui-telemetry ;;
  tools) pkg=stui-tools ;;
  tui) pkg=stui-tui ;;
  tui-kit) pkg=stui-tui-kit ;;
  skill-install) pkg=stui-skill-install ;;
  sandbox) pkg=stui-sandbox ;;
  palette) pkg=stui-palette ;;
  localization) pkg=stui-localization ;;
  memory) pkg=stui-memory ;;
  cloud-facts) pkg=stui-cloud-facts ;;
  app-server-protocol) pkg=stui-app-server-protocol ;;
  skills) pkg=stui-skills ;;
  plugins) pkg=stui-plugins ;;
  util) pkg=stui-util ;;
  dependencies) pkg=stui-dependencies ;;
  snapshot) pkg=stui-snapshot ;;
  lsp) pkg=stui-lsp ;;
  repl) pkg=stui-repl ;;
  workflow) pkg=stui-workflow ;;
  workflow-py) pkg=stui-workflow-py ;;
  tui-integration)
    pkg=stui-tui
    target=--test
    harness=integration
    ;;
  tui-cucumber)
    pkg=stui-tui
    target=--test
    harness=cucumber
    ;;
  hosts)
    exec bash "$repo_root/scripts/check-stui-rebrand.sh"
    ;;
  *)
    printf '%s\n' "dev-test: unknown area: $area (try --list)" >&2
    exit 2
    ;;
esac

use_nextest=0
_cw_nextest=${STUI_DEV_NEXTEST:-auto}
if stui_dev_cache_falsey "$_cw_nextest"; then
  use_nextest=0
elif command -v cargo-nextest >/dev/null 2>&1; then
  use_nextest=1
elif stui_dev_cache_truthy "$_cw_nextest"; then
  printf '%s\n' "dev-test: STUI_DEV_NEXTEST=${_cw_nextest} but cargo-nextest is not on PATH" >&2
  exit 2
fi

if [ "$target" = "--test" ]; then
  if [ "$use_nextest" -eq 1 ]; then
    set -- nextest run -p "$pkg" --test "$harness" --locked "$@"
  else
    set -- test -p "$pkg" --test "$harness" --locked "$@"
  fi
else
  if [ "$use_nextest" -eq 1 ]; then
    set -- nextest run -p "$pkg" --lib --locked "$@"
  else
    set -- test -p "$pkg" --lib --locked "$@"
  fi
fi

printf '+ cargo %s\n' "$*"
# Resolve the persistent cache before replacing HOME; dev-cargo applies the
# topology once, retaining Cargo's build-dir template and any caller overrides.
STUI_CACHE_ROOT=$(stui_dev_cache_root)
export STUI_CACHE_ROOT
# Engine acceptance launches the canonical CLI, which is not a binary target
# of the Engine library package. Build it with the same cache/lock topology.
if [ "$target" = "--test" ]; then
  "$repo_root/scripts/with-hermetic-test-home.sh" "$repo_root/scripts/dev-cargo.sh" \
    build -p stui-cli --bin stui --locked
fi
# libtest exits 0 when a filter matches nothing, which has been mistaken for
# a pass. With an explicit filter, refuse that green. (nextest already fails
# loud on an empty selection, so the guard only wraps libtest.)
#
# pipefail is not POSIX and probing it outside a subshell is fatal where it
# is unsupported: `set` is a special builtin, so an illegal option exits the
# shell outright with status 2 instead of returning a status a `&&` list can
# absorb. That killed this script on every filtered libtest run under dash
# (Ubuntu's /bin/sh, which is what CI and Debian users get) while passing on
# macOS. Probe in a subshell, and on shells without pipefail capture the run
# and replay it so the refusal below still applies; those shells lose live
# streaming for the duration of the filtered run, not the guard.
base_args=5
if [ "$target" = "--test" ]; then
  base_args=6
fi
if [ "$use_nextest" -eq 0 ] && [ "$#" -gt "$base_args" ]; then
  tmp_log=$(mktemp -t dev-test-log.XXXXXX)
  trap 'rm -f "$tmp_log"' EXIT INT TERM
  set +e
  if (set -o pipefail) 2>/dev/null; then
    set -o pipefail
    "$repo_root/scripts/with-hermetic-test-home.sh" "$repo_root/scripts/dev-cargo.sh" "$@" 2>&1 | tee "$tmp_log"
    test_status=$?
  else
    "$repo_root/scripts/with-hermetic-test-home.sh" "$repo_root/scripts/dev-cargo.sh" "$@" > "$tmp_log" 2>&1
    test_status=$?
    cat "$tmp_log"
  fi
  set -e
  if [ "$test_status" -eq 0 ]; then
    if grep -q 'test result:' "$tmp_log"; then
      if grep 'test result:' "$tmp_log" | grep -Eqv '(^|[^0-9])0 passed;'; then
        : # at least one binary ran tests
      else
        printf '%s\n' "dev-test: filter matched zero tests (every binary reports 0 passed); refusing green." >&2
        test_status=1
      fi
    else
      printf '%s\n' "dev-test: no 'test result:' lines in output; refusing green." >&2
      test_status=1
    fi
  fi
  rm -f "$tmp_log"
  trap - EXIT INT TERM
  exit "$test_status"
fi
exec "$repo_root/scripts/with-hermetic-test-home.sh" "$repo_root/scripts/dev-cargo.sh" "$@"
