#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
legacy=$(printf 'code''whale')
fail=0
if git grep -i -q "$legacy"; then
  echo "legacy product name found in tracked file contents:" >&2
  git grep -i -l "$legacy" >&2 || true
  fail=1
fi
if git ls-files | grep -i -q "$legacy"; then
  echo "legacy product name found in tracked filenames:" >&2
  git ls-files | grep -i "$legacy" >&2 || true
  fail=1
fi
exit "$fail"
