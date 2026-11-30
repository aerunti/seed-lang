#!/usr/bin/env bash
# macos_arm64_libs.sh - native arm64 seed-libs gate for the portable packages.
#
# Compiles the seed-libs unit tests with the compiler-owned Mach-O backend,
# signs them ad hoc and runs them natively.  Packages that still need Linux
# primitives (shared MMIO window, x86 SIMD crypto, signalfd/epoll) are listed
# as known gaps and are not part of this gate.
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
SEED0="$ROOT/bootstrap/seed0"

# Portable Seed packages that do not depend on Linux-only primitives.
CASES="text cli json i18n scan log asn1 bignum rsa ecdsa x509 crypto fs guard net http web tls sync channel task markdown template mem io"

pass=0; fail=0
for name in $CASES; do
  src="$LIBS/$name/tests/${name}_test.sd"
  out="$TMP/$name"
  if [ ! -f "$src" ]; then
    echo "FAIL $name: missing $src"
    fail=$((fail+1)); continue
  fi
  if [ "$name" = "io" ]; then
    # The language has no conditional import: the Linux epoll module and the
    # macOS poll/kqueue module share one API, and the gate runs the same test
    # against the macOS source in a temporary tree.
    rm -rf "$TMP/io-src"
    cp -R "$LIBS/io" "$TMP/io-src" || { echo "FAIL io: copy"; fail=$((fail+1)); continue; }
    if [ ! -f "$TMP/io-src/src/io_macos.sd" ]; then
      echo "FAIL io: io_macos.sd missing"
      fail=$((fail+1)); continue
    fi
    cp "$TMP/io-src/src/io_macos.sd" "$TMP/io-src/src/io.sd"
    src="$TMP/io-src/tests/io_test.sd"
  fi
  if ! "$SEED0" compiler/seedc.sd -- "$src" "$out" macos-arm64 >"$TMP/$name.build" 2>&1; then
    echo "FAIL $name: compile"
    sed 's/^/  /' "$TMP/$name.build" | head -4
    fail=$((fail+1)); continue
  fi
  chmod +x "$out" || { echo "FAIL $name: chmod"; fail=$((fail+1)); continue; }
  if ! codesign --force --sign - "$out" >/dev/null 2>&1; then
    echo "FAIL $name: codesign"; fail=$((fail+1)); continue
  fi
  (cd "$TMP" && perl -e 'alarm 30; exec @ARGV' "$out") >"$TMP/$name.out" 2>"$TMP/$name.err"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    echo "FAIL $name: run rc=$rc $(head -c 80 "$TMP/$name.err")"
    fail=$((fail+1)); continue
  fi
  if [ "$(cat "$TMP/$name.out")" != "ok" ]; then
    echo "FAIL $name: output $(head -c 80 "$TMP/$name.out")"
    fail=$((fail+1)); continue
  fi
  pass=$((pass+1))
done

echo "macos-arm64-libs: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
