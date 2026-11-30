#!/usr/bin/env bash
# macos_x86_64_selfhost.sh - the x86-64 compiler compiles itself on macOS.
#
# Stage 0 is the C bootstrap interpreter compiled on the host; it reads
# compiler/seedc.sd and emits a native x86-64 Mach-O compiler (gen1). gen1 then
# checks the compiler source and emits gen2, and gen2 emits gen3. The gate
# asserts the fixed point (gen2 and gen3 are byte-identical), that each stage
# checks the source, and that the self-hosted compiler still emits a running
# hello world. No clang, no SDK and no external linker are involved.
set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT" || exit 1

if [ "$(uname -s)" != "Darwin" ]; then
  echo "macos-x86-64-selfhost: skipped (requires macOS)"
  exit 0
fi
if [ "$(uname -m)" = "arm64" ]; then
  if ! arch -x86_64 /usr/bin/true >/dev/null 2>&1; then
    echo "macos-x86-64-selfhost: skipped (requires Rosetta 2 on Apple Silicon)"
    exit 0
  fi
fi
command -v file >/dev/null 2>&1 || {
  echo "macos-x86-64-selfhost: file is required" >&2
  exit 1
}

TMP=$(mktemp -d "${TMPDIR:-/tmp}/seed-x64-selfhost.XXXXXX") || exit 1
trap 'rm -rf "$TMP"' EXIT

if ! make -C bootstrap seed0 >"$TMP/bootstrap.log" 2>&1; then
  echo "macos-x86-64-selfhost: bootstrap failed" >&2
  sed 's/^/  /' "$TMP/bootstrap.log" >&2
  exit 1
fi
SEED0="$ROOT/bootstrap/seed0"

fail() {
  echo "macos-x86-64-selfhost: FAIL - $1" >&2
  [ -f "$TMP/stage.log" ] && sed 's/^/  /' "$TMP/stage.log" >&2
  exit 1
}

# stage OUT: emit a compiler for macos-x86-64 with the current stage.
stage() {
  out=$1
  "$SEED0" compiler/seedc.sd -- compiler/seedc.sd "$out" macos-x86-64 \
    >"$TMP/stage.log" 2>&1 || fail "did not emit $out"
  file "$out" | grep -q 'Mach-O 64-bit executable x86_64' \
    || fail "$out is not an x86-64 Mach-O"
  chmod +x "$out" || fail "chmod $out failed"
}

# check STAGE: run the stage's checker on the compiler source.
check() {
  "$1" --check compiler/seedc.sd >"$TMP/check.log" 2>&1 \
    || { sed 's/^/  /' "$TMP/check.log" >&2; fail "$1 --check compiler/seedc.sd failed"; }
}

stage "$TMP/gen1"
check "$TMP/gen1"

"$TMP/gen1" compiler/seedc.sd "$TMP/gen2" macos-x86-64 >"$TMP/g2.log" 2>&1 \
  || fail "gen1 did not emit gen2"
chmod +x "$TMP/gen2" || fail "chmod gen2 failed"
check "$TMP/gen2"

"$TMP/gen2" compiler/seedc.sd "$TMP/gen3" macos-x86-64 >"$TMP/g3.log" 2>&1 \
  || fail "gen2 did not emit gen3"
chmod +x "$TMP/gen3" || fail "chmod gen3 failed"

cmp -s "$TMP/gen2" "$TMP/gen3" \
  || fail "gen2 and gen3 differ (the self-host is not a fixed point)"

"$TMP/gen2" examples/01_hello.sd "$TMP/hello" macos-x86-64 \
  >"$TMP/hello.log" 2>&1 || fail "gen2 did not emit 01_hello"
chmod +x "$TMP/hello" || fail "chmod hello failed"
"$TMP/hello" >"$TMP/hello.out" 2>"$TMP/hello.err" \
  || fail "the self-hosted hello did not run"
cmp -s examples/01_hello.out "$TMP/hello.out" \
  || fail "the self-hosted hello output differs"

echo "macos-x86-64-selfhost: ok (seed0 -> gen1 -> gen2 -> gen3, fixed point, 01_hello)"
