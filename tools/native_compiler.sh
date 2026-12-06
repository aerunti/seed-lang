#!/usr/bin/env bash
# Builds (or reuses) the native seedc used by the compiler gates.
#
# This is the small part of the retired comparative harness that the codegen,
# arena and allocator gates still need. It is sourced, not executed:
#   . "$ROOT/tools/native_compiler.sh"
#   native_compiler
#   "$NC_PATH" program.sd output.elf
#
# SEEDC_NATIVE points at a prebuilt compiler; if it is unset or missing, the
# helper builds compiler/seedc.sd through tools/seed/seedbuild.sd into .build/.
# NC_PATH is empty on failure and NC_NOTE explains why.
set -u
export LC_ALL=C

NATIVE_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MROOT="$NATIVE_ROOT"
MSEEDC_SOURCE="$MROOT/compiler/seedc.sd"
MARTIFACT="${SEED_NATIVE_ARTIFACT:-$MROOT/.build/seedc-native}"
MCACHE="${SEED_NATIVE_CACHE:-$MROOT/.build/seedc-cache}"

sha256_file() { sha256sum -- "$1" | cut -d' ' -f1; }

# microseconds since the epoch, as an integer bash can subtract
_micros() { printf '%s' "${EPOCHREALTIME/./}"; }

native_compiler() {
    NC_PATH=""; NC_NOTE=""
    if [ -n "${SEEDC_NATIVE:-}" ] && [ -x "$SEEDC_NATIVE" ]; then
        NC_PATH="$SEEDC_NATIVE"
        NC_NOTE="named by SEEDC_NATIVE: not built from the tracked seedc source"
        return 0
    fi
    mkdir -p "$(dirname "$MARTIFACT")"
    if [ ! -x "$MROOT/bootstrap/seed0" ]; then
        make -C "$MROOT/bootstrap" seed0 >/dev/null 2>&1 || true
    fi
    echo "native-compiler: resolving compiler/seedc.sd (a cache miss costs several minutes)" >&2
    local start out rc=0 secs state target_arg=""
    case "$(uname -s)/$(uname -m)" in
        Darwin/arm64) target_arg="--target macos-arm64" ;;
    esac
    start=$(_micros)
    out=$(cd "$MROOT" && timeout 3600 "$MROOT/bootstrap/seed0" tools/seed/seedbuild.sd -- build \
        "$MSEEDC_SOURCE" --out "$MARTIFACT" --cache "$MCACHE" $target_arg 2>&1) || rc=$?
    secs=$(awk -v a="$start" -v b="$(_micros)" 'BEGIN{printf "%d", (b-a)/1e6+0.5}')
    if [ "$rc" -ne 0 ]; then
        local detail
        detail=$(printf '%s\n' "$out" | sed '/^[[:space:]]*$/d' | tail -1)
        NC_NOTE="native compiler build failed: ${detail:-no output}"
        NC_PATH=""
        return 0
    fi
    if printf '%s' "$out" | grep -q hit; then state="cache hit"; else state="rebuilt"; fi
    NC_PATH="$MARTIFACT"
    NC_NOTE="built from compiler/seedc.sd ($state in ${secs}s, source sha256 $(sha256_file "$MSEEDC_SOURCE" | cut -c1-12))"
}
