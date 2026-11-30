#!/usr/bin/env bash
# macos_arm64_libs.sh - native arm64 seed-libs gate.
#
# The package list and the compile/run/check loop are shared with the Linux
# seed-libs runner (seed-libs/tests/units.txt and tests/lib/units.sh).  This
# file only supplies the arm64 pieces: the seed0 compiler driver, the target
# word, ad-hoc signing, and the io module swap (io_macos.sd over io.sd) in a
# temporary overlay tree.
#
# Packages that still need Linux primitives (shared MMIO window, x86 SIMD
# crypto, signalfd/epoll) are excluded by the list; `io` is added here because
# the arm64 tree carries its macOS backend.
set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
LIBS="$ROOT/../seed-libs"
cd "$ROOT" || exit 1

if [ "$(uname -s)" != "Darwin" ] || [ "$(uname -m)" != "arm64" ]; then
  echo "macos-arm64-libs: skipped (requires macOS arm64)"
  exit 0
fi
if [ ! -d "$LIBS" ]; then
  echo "macos-arm64-libs: skipped (sibling seed-libs not found)"
  exit 0
fi
command -v codesign >/dev/null 2>&1 || { echo "macos-arm64-libs: codesign required" >&2; exit 1; }

TMP=$(mktemp -d "${TMPDIR:-/tmp}/seed-arm64-libs.XXXXXX") || exit 1
trap 'rm -rf "$TMP"' EXIT

if ! make -C bootstrap seed0 >"$TMP/bootstrap.log" 2>&1; then
  echo "macos-arm64-libs: bootstrap failed" >&2
  sed 's/^/  /' "$TMP/bootstrap.log" >&2
  exit 1
fi

# The Linux epoll module and the macOS poll/kqueue module share one API; the
# language has no conditional import, so the gate runs the same test against
# the macOS source in an overlay tree.
mkdir -p "$TMP/io-overlay"
cp -R "$LIBS/io" "$TMP/io-overlay/io" || exit 1
if [ ! -f "$TMP/io-overlay/io/src/io_macos.sd" ]; then
  echo "macos-arm64-libs: io_macos.sd missing" >&2
  exit 1
fi
cp "$TMP/io-overlay/io/src/io_macos.sd" "$TMP/io-overlay/io/src/io.sd"

# The shared driver calls COMPILER SRC OUT TARGET; tests/lib/macos_seedc.sh is
# exactly that CLI over `seed0 compiler/seedc.sd -- ... macos-arm64`.
export SEED_LANG_ROOT="$ROOT"
export SEED_MACOS_SEED0="$ROOT/bootstrap/seed0"
export RUN_UNITS_EXTRA="io"
export RUN_UNITS_OVERLAY="$TMP/io-overlay"
export RUN_UNITS_SIGN=1

pass=0
fail=0
. "$LIBS/tests/lib/units.sh"
run_units "$LIBS" "$ROOT/tests/lib/macos_seedc.sh" "macos-arm64" 30

echo "macos-arm64-libs: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
