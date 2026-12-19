#!/bin/sh
# Portable opt-in Cargo cache topology for Selfactor TUI worktrees.
#
# Isolated per-workspace intermediates (Cargo build-dir + {workspace-path-hash})
# plus optional shared sccache. Never hard-codes a machine path. Does not
# change product behavior. This file is safe to source from other /bin/sh
# helpers; the CLI path is the only one that calls `set -eu` and `exit`.
#
# Usage:
#   . scripts/dev-cache.sh && stui_dev_cache_apply
#   scripts/dev-cache.sh --status
#   scripts/dev-cache.sh --self-check
#   scripts/dev-cache.sh --print-exports
#   scripts/dev-cache.sh --help
#
# Environment:
#   STUI_CACHE_ROOT        cache root (default:
#                               ${XDG_CACHE_HOME:-$HOME/.cache}/stui)
#   STUI_DEV_CACHE         auto|1|force|local|0   (default auto)
#                               auto/1/force = isolated build-dir (still
#                                       respects an already-set
#                                       CARGO_TARGET_DIR / CARGO_BUILD_BUILD_DIR)
#                               local = keep compiling into ./target
#                               0     = do nothing
#   STUI_SCCACHE           auto|1|0         (default auto)
#                               auto  = wrap rustc only when incremental is
#                                       already off and sccache is on PATH
#                               1     = request CARGO_INCREMENTAL=0 (unless
#                                       the caller already set it to on) and
#                                       wrap if sccache exists
#                               0     = never wrap
#   STUI_DEV_CACHE_QUIET   1 to suppress the one-line status
#   STUI_DEV_CACHE_REPO_ROOT
#                               workspace root used for ./target detection
#                               (default: $PWD)
#   STUI_RUSTC_COMMIT      override the rustc commit used to namespace
#                               SCCACHE_DIR (tests / offline hosts)
#
# sccache cannot cache incremental units. This helper never enables the
# wrapper while CARGO_INCREMENTAL is on, and it never turns incremental off
# unless STUI_SCCACHE=1. Everyday edits stay on cargo's incremental
# default. New-worktree / CI-like rebuilds that already set
# CARGO_INCREMENTAL=0 get the measured shared-compiler-output path.

stui_dev_cache_truthy() {
  case ${1:-} in
    1|true|yes|on|force) return 0 ;;
    *) return 1 ;;
  esac
}

stui_dev_cache_falsey() {
  case ${1:-} in
    0|false|no|off|never|disabled) return 0 ;;
    *) return 1 ;;
  esac
}

stui_dev_cache_root() {
  if [ -n "${STUI_CACHE_ROOT:-}" ]; then
    printf '%s\n' "$STUI_CACHE_ROOT"
    return
  fi
  if [ -n "${XDG_CACHE_HOME:-}" ]; then
    printf '%s\n' "$XDG_CACHE_HOME/stui"
    return
  fi
  if [ -n "${HOME:-}" ]; then
    printf '%s\n' "$HOME/.cache/stui"
    return
  fi
  printf '%s\n' "${TMPDIR:-/tmp}/stui-cache"
}

stui_dev_cache_repo_root() {
  if [ -n "${STUI_DEV_CACHE_REPO_ROOT:-}" ]; then
    printf '%s\n' "$STUI_DEV_CACHE_REPO_ROOT"
    return
  fi
  pwd
}

stui_dev_cache_rustc_commit() {
  if [ -n "${STUI_RUSTC_COMMIT:-}" ]; then
    printf '%s\n' "$STUI_RUSTC_COMMIT"
    return
  fi
  # rustc -vV is cheap and does not start a compile.
  _cw_out=$(rustc -vV 2>/dev/null || true)
  _cw_commit=$(printf '%s\n' "$_cw_out" | awk '/^commit-hash:/{print $2; exit}')
  if [ -n "$_cw_commit" ]; then
    printf '%s\n' "$_cw_commit"
  else
    printf '%s\n' "unknown"
  fi
}

stui_dev_cache_cargo_version_mm() {
  # cargo 1.97.0 -> 1097. Empty if cargo is missing or unparsable.
  cargo --version 2>/dev/null | awk '{
    split($2, a, ".")
    if (a[1] ~ /^[0-9]+$/ && a[2] ~ /^[0-9]+$/)
      printf "%d\n", a[1]*1000+a[2]
  }'
}

# Stable 16-hex-char fingerprint of a path. Used only for the pre-1.91
# CARGO_TARGET_DIR fallback; Cargo 1.91+ expands {workspace-path-hash}.
stui_dev_cache_path_fingerprint() {
  if command -v sha256sum >/dev/null 2>&1; then
    printf '%s' "$1" | sha256sum | awk '{print substr($1,1,16)}'
  elif command -v shasum >/dev/null 2>&1; then
    printf '%s' "$1" | shasum -a 256 | awk '{print substr($1,1,16)}'
  elif command -v openssl >/dev/null 2>&1; then
    printf '%s' "$1" | openssl dgst -sha256 | awk '{print substr($NF,1,16)}'
  else
    printf '%s' "$1" | cksum | awk '{printf "%s%08s\n", $1, $2}' | tr ' ' '0'
  fi
}

stui_dev_cache_incremental_off() {
  case ${CARGO_INCREMENTAL:-} in
    0|false|no|off) return 0 ;;
    *) return 1 ;;
  esac
}

stui_dev_cache_incremental_on() {
  case ${CARGO_INCREMENTAL:-} in
    1|true|yes|on) return 0 ;;
    *) return 1 ;;
  esac
}

stui_dev_cache_sccache_bin() {
  command -v sccache 2>/dev/null || true
}

stui_dev_cache_log() {
  if [ "${STUI_DEV_CACHE_QUIET:-}" = 1 ]; then
    return 0
  fi
  printf 'dev-cache: %s\n' "$*" >&2
}

# Free space (in GiB, integer, truncated) on the filesystem holding $1, or
# empty when it cannot be determined. `df -Pk` is the POSIX-portable form and
# behaves the same on macOS and Linux.
stui_dev_cache_free_gib() {
  _cw_probe=$1
  # Walk up to the nearest existing ancestor: the cache root usually does not
  # exist yet on a first run, and df needs a real path.
  while [ -n "$_cw_probe" ] && [ ! -d "$_cw_probe" ]; do
    _cw_parent=$(dirname -- "$_cw_probe")
    [ "$_cw_parent" = "$_cw_probe" ] && break
    _cw_probe=$_cw_parent
  done
  [ -d "$_cw_probe" ] || return 0
  df -Pk -- "$_cw_probe" 2>/dev/null | awk 'NR==2 { print int($4 / 1048576) }'
}

# A cold workspace build-dir is ~6 GB, and cargo writes it incrementally, so a
# volume that runs out mid-build leaves a half-written cache and a failed run.
# Worse, on the host where this was added the low volume was also $TMPDIR's:
# the shell tool's spill `tempfile` fails on a full disk, which is the exact
# wedge #5465 was filed for. Warn before the build starts rather than after it
# dies, and name the override that fixes it.
STUI_DEV_CACHE_MIN_FREE_GIB=${STUI_DEV_CACHE_MIN_FREE_GIB:-15}

stui_dev_cache_warn_low_space() {
  _cw_root=$1
  _cw_free=$(stui_dev_cache_free_gib "$_cw_root")
  [ -n "$_cw_free" ] || return 0
  [ "$_cw_free" -lt "$STUI_DEV_CACHE_MIN_FREE_GIB" ] || return 0
  stui_dev_cache_log \
    "WARNING: only ${_cw_free}GiB free on the volume holding ${_cw_root}; a cold build-dir is ~6GB."
  stui_dev_cache_log \
    "         Set STUI_CACHE_ROOT=<dir on a roomier volume> (threshold: STUI_DEV_CACHE_MIN_FREE_GIB)."
}

# Apply the topology to the current shell. Idempotent. Never overrides an
# already-set CARGO_TARGET_DIR, CARGO_BUILD_BUILD_DIR, RUSTC_WRAPPER, or
# SCCACHE_DIR.
stui_dev_cache_apply() {
  STUI_DEV_CACHE_MODE=${STUI_DEV_CACHE_MODE:-}
  # Re-entry after a previous apply in this shell: keep the first decision
  # unless the caller unset the mode (tests do that between cases).
  if [ -n "${STUI_DEV_CACHE_APPLIED:-}" ] && [ -n "${STUI_DEV_CACHE_MODE:-}" ]; then
    return 0
  fi

  _cw_want=${STUI_DEV_CACHE:-auto}
  _cw_root=$(stui_dev_cache_root)
  _cw_sccache_want=${STUI_SCCACHE:-auto}
  _cw_commit=$(stui_dev_cache_rustc_commit)
  STUI_DEV_CACHE_SCCACHE_DIR=${SCCACHE_DIR:-${_cw_root}/sccache/${_cw_commit}}
  STUI_DEV_CACHE_BUILD_DIR=${_cw_root}/build/'{workspace-path-hash}'
  STUI_DEV_CACHE_LEGACY_TARGET_DIR=${_cw_root}/target/$(stui_dev_cache_path_fingerprint "$(stui_dev_cache_repo_root)")

  if stui_dev_cache_falsey "$_cw_want"; then
    STUI_DEV_CACHE_MODE=disabled
    STUI_DEV_CACHE_SCCACHE=disabled
    STUI_DEV_CACHE_APPLIED=1
    export STUI_DEV_CACHE_MODE STUI_DEV_CACHE_SCCACHE
    stui_dev_cache_log "disabled (STUI_DEV_CACHE=${_cw_want})"
    return 0
  fi

  if [ -n "${CARGO_TARGET_DIR:-}" ]; then
    STUI_DEV_CACHE_MODE=inherited-target-dir
  elif [ -n "${CARGO_BUILD_BUILD_DIR:-}" ]; then
    STUI_DEV_CACHE_MODE=inherited-build-dir
  elif [ "$_cw_want" = local ]; then
    # Explicit stay-in-./target. A stub target/ created by a previous
    # isolated build-dir run is not a reason to abandon isolation: Cargo
    # still writes CACHEDIR.TAG (and sometimes finals) under ./target
    # when build-dir is split, and treating that as "warm" made the
    # second command recompile everything into a second tree.
    STUI_DEV_CACHE_MODE=existing-target
  else
    STUI_DEV_CACHE_MODE=isolated-build-dir
  fi

  case $STUI_DEV_CACHE_MODE in
    force-isolated|isolated-build-dir)
      _cw_mm=$(stui_dev_cache_cargo_version_mm)
      if [ -n "$_cw_mm" ] && [ "$_cw_mm" -lt 1091 ]; then
        # Cargo 1.91 introduced build.build-dir. Older cargo only isolates
        # via CARGO_TARGET_DIR; keep that fallback per-workspace.
        if [ -z "${CARGO_TARGET_DIR:-}" ]; then
          CARGO_TARGET_DIR=$STUI_DEV_CACHE_LEGACY_TARGET_DIR
          export CARGO_TARGET_DIR
        fi
        STUI_DEV_CACHE_MODE=${STUI_DEV_CACHE_MODE}-legacy-target-dir
      else
        CARGO_BUILD_BUILD_DIR=$STUI_DEV_CACHE_BUILD_DIR
        export CARGO_BUILD_BUILD_DIR
        mkdir -p "$_cw_root/build" 2>/dev/null || true
      fi
      ;;
  esac

  # sccache: never wrap incremental rustc. Missing binary is a fallback,
  # not an error.
  if stui_dev_cache_falsey "$_cw_sccache_want"; then
    STUI_DEV_CACHE_SCCACHE=disabled
  elif [ -n "${RUSTC_WRAPPER:-}" ]; then
    case $RUSTC_WRAPPER in
      *sccache*) STUI_DEV_CACHE_SCCACHE=external-sccache ;;
      *) STUI_DEV_CACHE_SCCACHE=external-wrapper ;;
    esac
  else
    if stui_dev_cache_truthy "$_cw_sccache_want" && ! stui_dev_cache_incremental_on; then
      # Request the measured new-worktree / CI-like topology.
      if [ -z "${CARGO_INCREMENTAL:-}" ]; then
        CARGO_INCREMENTAL=0
        export CARGO_INCREMENTAL
      fi
    fi
    if ! stui_dev_cache_incremental_off; then
      STUI_DEV_CACHE_SCCACHE=skipped-incremental
    else
      _cw_bin=$(stui_dev_cache_sccache_bin)
      if [ -z "$_cw_bin" ]; then
        STUI_DEV_CACHE_SCCACHE=not-found
      else
        RUSTC_WRAPPER=$_cw_bin
        export RUSTC_WRAPPER
        if [ -z "${SCCACHE_DIR:-}" ]; then
          SCCACHE_DIR=$STUI_DEV_CACHE_SCCACHE_DIR
          export SCCACHE_DIR
        fi
        mkdir -p "$SCCACHE_DIR" 2>/dev/null || true
        STUI_DEV_CACHE_SCCACHE=enabled
      fi
    fi
  fi

  STUI_DEV_CACHE_APPLIED=1
  export STUI_DEV_CACHE_MODE STUI_DEV_CACHE_SCCACHE
  export STUI_DEV_CACHE_SCCACHE_DIR

  _cw_line="mode=${STUI_DEV_CACHE_MODE} sccache=${STUI_DEV_CACHE_SCCACHE}"
  case $STUI_DEV_CACHE_MODE in
    isolated-build-dir*|force-isolated*)
      _cw_line="${_cw_line} build-dir=${CARGO_BUILD_BUILD_DIR:-${CARGO_TARGET_DIR:-unset}}"
      ;;
    inherited-target-dir)
      _cw_line="${_cw_line} CARGO_TARGET_DIR=${CARGO_TARGET_DIR}"
      ;;
    inherited-build-dir)
      _cw_line="${_cw_line} CARGO_BUILD_BUILD_DIR=${CARGO_BUILD_BUILD_DIR}"
      ;;
    existing-target)
      _cw_line="${_cw_line} using ./target (STUI_DEV_CACHE=local)"
      ;;
  esac
  if [ "${STUI_DEV_CACHE_SCCACHE}" = enabled ]; then
    _cw_line="${_cw_line} SCCACHE_DIR=${SCCACHE_DIR} rustc=${_cw_commit}"
  fi
  stui_dev_cache_log "$_cw_line"
  case $STUI_DEV_CACHE_MODE in
    disabled|existing-target) ;;
    *) stui_dev_cache_warn_low_space "$(stui_dev_cache_root)" ;;
  esac
}

stui_dev_cache_status() {
  _cw_tmpl=${STUI_DEV_CACHE_BUILD_DIR:-}
  if [ -z "$_cw_tmpl" ]; then
    _cw_tmpl=$(stui_dev_cache_root)/build/'{workspace-path-hash}'
  fi
  printf '%s\n' \
    "cache_root=$(stui_dev_cache_root)" \
    "repo_root=$(stui_dev_cache_repo_root)" \
    "mode=${STUI_DEV_CACHE_MODE:-unset}" \
    "sccache=${STUI_DEV_CACHE_SCCACHE:-unset}" \
    "build_dir_template=${_cw_tmpl}" \
    "CARGO_BUILD_BUILD_DIR=${CARGO_BUILD_BUILD_DIR:-<unset>}" \
    "CARGO_TARGET_DIR=${CARGO_TARGET_DIR:-<unset>}" \
    "CARGO_INCREMENTAL=${CARGO_INCREMENTAL:-<unset>}" \
    "RUSTC_WRAPPER=${RUSTC_WRAPPER:-<unset>}" \
    "SCCACHE_DIR=${SCCACHE_DIR:-<unset>}" \
    "rustc_commit=$(stui_dev_cache_rustc_commit)" \
    "sccache_bin=$(stui_dev_cache_sccache_bin)"
}

stui_dev_cache_write_owner() {
  _cw_tmpl=${1:-${CARGO_BUILD_BUILD_DIR:-}}
  [ -n "$_cw_tmpl" ] || return 0
  command -v cargo >/dev/null 2>&1 || return 0
  _cw_repo=$(stui_dev_cache_repo_root)
  _cw_canon=$(CDPATH='' cd -- "$_cw_repo" 2>/dev/null && pwd -P) || _cw_canon=$_cw_repo
  case $_cw_canon in
    /*) ;;
    *) return 0 ;;
  esac
  _cw_meta=$(CARGOWHALE=off cargo metadata --no-deps --format-version 1 --offline \
    --manifest-path "$_cw_canon/Cargo.toml" \
    --config "build.build-dir = \"${_cw_tmpl}\"" 2>/dev/null || true)
  [ -n "$_cw_meta" ] || return 0
  if command -v python3 >/dev/null 2>&1; then
    _cw_resolved=$(printf '%s' "$_cw_meta" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("build_directory") or "")' 2>/dev/null || true)
  else
    _cw_resolved=$(printf '%s' "$_cw_meta" | sed -n 's/.*"build_directory"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1)
  fi
  case $_cw_resolved in
    /*) ;;
    *) return 0 ;;
  esac
  case $_cw_resolved in
    *'{workspace-path-hash}'*) return 0 ;;
  esac
  _cw_owner_file=$_cw_resolved/.cw-owner
  [ ! -L "$_cw_owner_file" ] || return 0
  if [ -f "$_cw_owner_file" ]; then
    IFS= read -r _cw_existing <"$_cw_owner_file" 2>/dev/null || _cw_existing=
    if [ "$_cw_existing" = "$_cw_canon" ]; then
      return 0
    fi
  fi
  mkdir -p "$_cw_resolved" 2>/dev/null || return 0
  _cw_tmp="$_cw_resolved/.cw-owner.tmp.$$"
  _cw_ts=$(date -u +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || printf 'unknown')
  if printf '%s\n%s\n' "$_cw_canon" "$_cw_ts" >"$_cw_tmp" 2>/dev/null; then
    mv -f "$_cw_tmp" "$_cw_owner_file" 2>/dev/null || rm -f "$_cw_tmp" 2>/dev/null || true
  else
    rm -f "$_cw_tmp" 2>/dev/null || true
  fi
}

# Extra cargo CLI flags that force template expansion of build-dir.
# CARGO_BUILD_BUILD_DIR is still exported for nested tools; --config is
# what Cargo documents as supporting {workspace-path-hash}.
stui_dev_cache_exec_cargo() {
  case ${STUI_DEV_CACHE_MODE:-} in
    isolated-build-dir|force-isolated)
      if [ -n "${CARGO_BUILD_BUILD_DIR:-}" ]; then
        stui_dev_cache_write_owner "${CARGO_BUILD_BUILD_DIR}"
        _cw_build_dir_cfg="build.build-dir = \"${CARGO_BUILD_BUILD_DIR}\""
        case ${1:-} in
          +*)
            if [ "${2:-}" = nextest ] && [ "$#" -ge 3 ]; then
              case $3 in
                -*)
                  _cw_tc=$1
                  shift
                  set -- "$_cw_tc" --config "$_cw_build_dir_cfg" "$@"
                  ;;
                *)
                  _cw_tc=$1
                  _cw_nx1=$2
                  _cw_nx2=$3
                  shift 3
                  set -- "$_cw_tc" "$_cw_nx1" "$_cw_nx2" --config "$_cw_build_dir_cfg" "$@"
                  ;;
              esac
            else
              _cw_tc=$1
              shift
              set -- "$_cw_tc" --config "$_cw_build_dir_cfg" "$@"
            fi
            ;;
          nextest)
            if [ "$#" -ge 2 ]; then
              case $2 in
                -*) set -- --config "$_cw_build_dir_cfg" "$@" ;;
                *)
                  _cw_nx1=$1
                  _cw_nx2=$2
                  shift 2
                  set -- "$_cw_nx1" "$_cw_nx2" --config "$_cw_build_dir_cfg" "$@"
                  ;;
              esac
            else
              set -- --config "$_cw_build_dir_cfg" "$@"
            fi
            ;;
          *)
            set -- --config "$_cw_build_dir_cfg" "$@"
            ;;
        esac
      fi
      ;;
  esac
  # One Cargo build per machine: separate target dirs do not make concurrent
  # builds safe on a memory-constrained host (scripts/build-lock.py).
  _cw_lock_script=${repo_root:-.}/scripts/build-lock.py
  if ! stui_dev_cache_falsey "${STUI_BUILD_LOCK:-1}" \
    && [ -z "${STUI_BUILD_LOCK_HELD:-}" ] \
    && [ -f "$_cw_lock_script" ] \
    && command -v python3 >/dev/null 2>&1; then
    _cw_lock_file=${STUI_BUILD_LOCK_FILE:-$(stui_dev_cache_root)/build.lock}
    if stui_dev_cache_runs_tests "$@"; then
      case $_cw_sub in
        'nextest run'|'nextest r')
          CARGOWHALE=off exec python3 "$_cw_lock_script" --nextest-split "$_cw_lock_file" -- cargo "$@"
          ;;
      esac
      stui_dev_cache_compile_tests "$@" || exit $?
      CARGOWHALE=off exec cargo "$@"
    fi
    CARGOWHALE=off exec python3 "$_cw_lock_script" "$_cw_lock_file" -- cargo "$@"
  fi
  CARGOWHALE=off exec cargo "$@"
}

stui_dev_cache_runs_tests() {
  _cw_sub=
  _cw_skip_value=0
  for _cw_arg do
    if [ "$_cw_skip_value" = 1 ]; then
      _cw_skip_value=0
      continue
    fi
    case $_cw_arg in
      --) break ;;
      --no-run|--doc|--help|-h) return 1 ;;
      --config) _cw_skip_value=1 ;;
      +*|-*) ;;
      *)
        case $_cw_sub in
          '') _cw_sub=$_cw_arg ;;
          nextest) _cw_sub="nextest $_cw_arg" ;;
        esac
        ;;
    esac
  done
  case $_cw_sub in
    test|t|'nextest run'|'nextest r') return 0 ;;
  esac
  return 1
}

stui_dev_cache_compile_tests() {
  _cw_left=$#
  _cw_placed=0
  while [ "$_cw_left" -gt 0 ]; do
    _cw_arg=$1
    shift
    if [ "$_cw_placed" = 0 ] && [ "$_cw_arg" = -- ]; then
      set -- "$@" --no-run
      _cw_placed=1
    fi
    set -- "$@" "$_cw_arg"
    _cw_left=$((_cw_left - 1))
  done
  [ "$_cw_placed" = 1 ] || set -- "$@" --no-run
  CARGOWHALE=off python3 "$_cw_lock_script" "$_cw_lock_file" -- cargo "$@"
}

stui_dev_cache_print_export() {
  [ -n "$2" ] || return 0
  printf "export %s='" "$1"
  _cw_export_value=$2
  while [ "${_cw_export_value#*\'}" != "$_cw_export_value" ]; do
    printf '%s%s' "${_cw_export_value%%\'*}" "'\\''"
    _cw_export_value=${_cw_export_value#*\'}
  done
  printf "%s'\n" "$_cw_export_value"
}

stui_dev_cache_print_exports() {
  stui_dev_cache_print_export CARGO_BUILD_BUILD_DIR "${CARGO_BUILD_BUILD_DIR:-}"
  stui_dev_cache_print_export CARGO_TARGET_DIR "${CARGO_TARGET_DIR:-}"
  stui_dev_cache_print_export CARGO_INCREMENTAL "${CARGO_INCREMENTAL:-}"
  stui_dev_cache_print_export RUSTC_WRAPPER "${RUSTC_WRAPPER:-}"
  stui_dev_cache_print_export SCCACHE_DIR "${SCCACHE_DIR:-}"
  stui_dev_cache_print_export STUI_DEV_CACHE_MODE "${STUI_DEV_CACHE_MODE:-}"
  stui_dev_cache_print_export STUI_DEV_CACHE_SCCACHE "${STUI_DEV_CACHE_SCCACHE:-}"
}

stui_dev_cache_self_check() {
  _cw_fail=0
  _cw_root=$(stui_dev_cache_root)
  _cw_home=${HOME:-}
  _cw_xdg=${XDG_CACHE_HOME:-}

  if [ -z "${STUI_CACHE_ROOT:-}" ]; then
    if [ -n "$_cw_xdg" ]; then
      case $_cw_root in
        "$_cw_xdg"/stui) ;;
        *)
          printf 'self-check: expected XDG default %s/stui, got %s\n' "$_cw_xdg" "$_cw_root" >&2
          _cw_fail=1
          ;;
      esac
    elif [ -n "$_cw_home" ]; then
      case $_cw_root in
        "$_cw_home"/.cache/stui) ;;
        *)
          printf 'self-check: expected HOME default %s/.cache/stui, got %s\n' "$_cw_home" "$_cw_root" >&2
          _cw_fail=1
          ;;
      esac
    fi
  fi

  case ${CARGO_BUILD_BUILD_DIR:-} in
    *'{workspace-path-hash}'*)
      ;;
    '')
      case ${STUI_DEV_CACHE_MODE:-} in
        isolated-build-dir|force-isolated)
          printf 'self-check: isolated mode did not set CARGO_BUILD_BUILD_DIR\n' >&2
          _cw_fail=1
          ;;
      esac
      ;;
    *)
      case ${STUI_DEV_CACHE_MODE:-} in
        isolated-build-dir|force-isolated)
          printf 'self-check: isolated build-dir lacks {workspace-path-hash}: %s\n' "$CARGO_BUILD_BUILD_DIR" >&2
          _cw_fail=1
          ;;
      esac
      ;;
  esac

  if [ "${STUI_DEV_CACHE_SCCACHE:-}" = enabled ]; then
    if ! stui_dev_cache_incremental_off; then
      printf 'self-check: sccache enabled while incremental is not off\n' >&2
      _cw_fail=1
    fi
    case ${RUSTC_WRAPPER:-} in
      *sccache*) ;;
      *)
        printf 'self-check: sccache enabled but RUSTC_WRAPPER=%s\n' "${RUSTC_WRAPPER:-<unset>}" >&2
        _cw_fail=1
        ;;
    esac
  fi

  if [ "${STUI_DEV_CACHE_SCCACHE:-}" = not-found ]; then
    if [ -n "${RUSTC_WRAPPER:-}" ]; then
      printf 'self-check: missing sccache must not set RUSTC_WRAPPER (%s)\n' "$RUSTC_WRAPPER" >&2
      _cw_fail=1
    fi
  fi

  if [ "$_cw_fail" -eq 0 ]; then
    printf 'dev-cache: self-check ok\n'
    return 0
  fi
  printf 'dev-cache: self-check FAILED\n' >&2
  return 1
}

stui_dev_cache_usage() {
  cat <<'EOF'
usage: scripts/dev-cache.sh --status|--self-check|--print-exports|--help

Portable opt-in Cargo cache topology. Source this file and call
stui_dev_cache_apply from scripts/dev-test.sh / scripts/dev-cargo.sh.

  --status          apply (if needed) and print key=value status
  --self-check      apply and check portable defaults / sccache fallback
  --print-exports   apply and print export statements for eval
  --help            this message

Environment overrides are documented at the top of this file. Defaults
never contain a machine-specific absolute path.
EOF
}

# CLI only when this file is the executed program, not when sourced.
case ${0##*/} in
  dev-cache.sh)
    set -eu
    _cw_cmd=${1:---status}
    case $_cw_cmd in
      --status|-s)
        stui_dev_cache_apply
        stui_dev_cache_status
        ;;
      --self-check)
        stui_dev_cache_apply
        stui_dev_cache_status
        stui_dev_cache_self_check
        ;;
      --print-exports)
        stui_dev_cache_apply
        stui_dev_cache_print_exports
        ;;
      --help|-h)
        stui_dev_cache_usage
        ;;
      *)
        stui_dev_cache_usage >&2
        exit 2
        ;;
    esac
    ;;
esac
