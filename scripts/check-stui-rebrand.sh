#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
grep -q 'github.com/selfactor/stui' Cargo.toml
grep -q 'name = "stui"' crates/cli/Cargo.toml
grep -q 'Selfactor TUI' README.md
grep -q 'pub const STUI_APP_DIR' crates/paths/src/lib.rs
old_domain=$(printf 'stui''.net')
if git grep -F -q "$old_domain"; then
  echo "former product domain still referenced:" >&2
  git grep -F -l "$old_domain" >&2 || true
  exit 1
fi
grep -q 'tui.selfactor.io' web/cloudflare.config.ts
grep -q 'stui.selfactor.io' web/cloudflare.config.ts
grep -q 'stui.selfactor.io' web/middleware.ts
grep -q 'telemetry.selfactor.io' crates/config/src/telemetry.rs
grep -q 'app.selfactor.io' crates/account-cli/src/lib.rs
grep -q 'api.selfactor.io' crates/config/assets/provider_descriptors.json
grep -q 'downloads.selfactor.io' web/lib/desktop-release.ts
git grep -q 'docs.selfactor.io'
git grep -q 'telemetry-stats.selfactor.io'
cargo build --bin stui
target_dir="${CARGO_TARGET_DIR:-target}"
test -x "$target_dir/debug/stui"
echo "stui rebrand check passed: $target_dir/debug/stui"
