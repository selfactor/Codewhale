#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
grep -q 'github.com/selfactor/stui' Cargo.toml
grep -q 'name = "stui"' crates/cli/Cargo.toml
grep -q 'Selfactor TUI' README.md
grep -q 'pub const STUI_APP_DIR' crates/paths/src/lib.rs
cargo build --bin stui
target_dir="${CARGO_TARGET_DIR:-target}"
test -x "$target_dir/debug/stui"
echo "stui rebrand check passed: $target_dir/debug/stui"
