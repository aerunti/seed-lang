#!/bin/sh
# macos_seedc.sh - a seedc-compatible driver for the native macOS arm64 gate.
#
# The behavior gates call a compiler as `seedc SOURCE OUTPUT [TARGET]`.  On
# macOS the only available compiler is the C stage-0 interpreter plus the Seed
# compiler source, so this driver runs
#
#     seed0 compiler/seedc.sd -- SOURCE OUTPUT macos-arm64
#
# and ad-hoc signs the Mach-O it produced.  SEED_LANG_ROOT names the checkout
# and SEED_MACOS_SEED0 the stage-0 binary, so a copy of this file in a test's
# temporary directory still resolves them; without those variables the script
# falls back to its own location.
set -u

ROOT="${SEED_LANG_ROOT:-}"
if [ -z "$ROOT" ]; then
  ROOT=$(cd "$(dirname "$0")/../.." 2>/dev/null && pwd) || ROOT=""
fi
SEED0="${SEED_MACOS_SEED0:-}"
if [ -z "$SEED0" ]; then
  for cand in "$ROOT/bootstrap/seed0" "$ROOT/.build/seed0"; do
    [ -x "$cand" ] && { SEED0="$cand"; break; }
  done
fi
if [ -z "$ROOT" ] || [ ! -f "$ROOT/compiler/seedc.sd" ]; then
  echo "macos-seedc: cannot find the seed-lang checkout (set SEED_LANG_ROOT)" >&2
  exit 1
fi
if [ -z "$SEED0" ] || [ ! -x "$SEED0" ]; then
  echo "macos-seedc: cannot find seed0 (set SEED_MACOS_SEED0)" >&2
  exit 1
fi

src=""; out=""; target=""
for arg in "$@"; do
  case "$arg" in
    --check|--emit-asm|--opt|-g|--lir|--dump-*)
      echo "macos-seedc: mode flag $arg is not supported by this gate driver" >&2
      exit 2
      ;;
    bare|windows|macos-arm64|linux)
      target="$arg"
      ;;
    *)
      if [ -z "$src" ]; then src="$arg"; else out="$arg"; fi
      ;;
  esac
done
if [ -z "$src" ] || [ -z "$out" ]; then
  echo "usage: macos-seedc SOURCE OUTPUT [macos-arm64]" >&2
  exit 2
fi
if [ -z "$target" ]; then target="macos-arm64"; fi

"$SEED0" "$ROOT/compiler/seedc.sd" -- "$src" "$out" "$target"
rc=$?
[ "$rc" -eq 0 ] || exit "$rc"
if [ "$target" = "macos-arm64" ] && [ -s "$out" ]; then
  chmod +x "$out" 2>/dev/null || true
  codesign --force --sign - "$out" >/dev/null 2>&1 || true
fi
exit 0
