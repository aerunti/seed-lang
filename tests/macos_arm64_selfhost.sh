#!/usr/bin/env bash
# macos_arm64_selfhost.sh - the arm64 compiler compiles itself on macOS.
#
# Stage 0 is the C bootstrap interpreter compiled on the host; it reads
# compiler/seedc.sd and emits a native arm64 Mach-O compiler (gen2). gen2 then
# compiles the compiler source twice (determinism), and the next stage must be
# byte-identical to the previous one (fixed point). Every comparison is on the
# raw unsigned image: codesign appends an ad-hoc identifier derived from the
# output filename, so only the runnable copies are signed.
#
#   seed0  -> gen2  (raw gen2a == gen2b, seed0 deterministic)
#   gen2   -> gen3  (raw gen3a == gen3b, gen2 deterministic)
#   gen3   -> gen4  (raw gen4 == gen3, fixed point)
#   gen3   -> hello (twice; raw hello1 == hello2, then runs)
set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT" || exit 1

if [ "$(uname -s)" != "Darwin" ] || [ "$(uname -m)" != "arm64" ]; then
  echo "macos-arm64-selfhost: skipped (requires macOS arm64)"
  exit 0
fi
command -v codesign >/dev/null 2>&1 || {
  echo "macos-arm64-selfhost: codesign is required" >&2
  exit 1
}
command -v file >/dev/null 2>&1 || {
  echo "macos-arm64-selfhost: file is required" >&2
  exit 1
}

TMP=$(mktemp -d "${TMPDIR:-/tmp}/seed-arm64-selfhost.XXXXXX") || exit 1
cleanup() {
  if [ "${KEEP_TMP:-0}" = "1" ]; then
    echo "macos-arm64-selfhost: kept $TMP" >&2
  else
    rm -rf "$TMP"
  fi
}
trap cleanup EXIT

if ! make -C bootstrap seed0 >"$TMP/bootstrap.log" 2>&1; then
  echo "macos-arm64-selfhost: bootstrap failed" >&2
  sed 's/^/  /' "$TMP/bootstrap.log" >&2
  exit 1
fi
SEED0="$ROOT/bootstrap/seed0"

fail() {
  echo "macos-arm64-selfhost: FAIL - $1" >&2
  [ -f "$TMP/stage.log" ] && sed 's/^/  /' "$TMP/stage.log" >&2
  [ -f "$TMP/hello.err" ] && {
    echo "  hello stderr:" >&2
    sed 's/^/  /' "$TMP/hello.err" >&2
  }
  [ -f "$TMP/hello.out" ] && {
    echo "  hello stdout:" >&2
    sed 's/^/  /' "$TMP/hello.out" >&2
  }
  exit 1
}

emit() { # emit COMPILER OUT
  "$1" compiler/seedc.sd "$2" macos-arm64 >"$TMP/stage.log" 2>&1 \
    || fail "$1 did not emit $2"
  file "$2" | grep -q 'Mach-O 64-bit executable arm64' \
    || fail "$2 is not an arm64 Mach-O"
}

sign() { # sign IN OUT
  cp "$1" "$2" || fail "copy $1 failed"
  chmod +x "$2" || fail "chmod $2 failed"
  codesign --force --sign - "$2" >/dev/null 2>&1 \
    || fail "codesign $2 failed"
}

# seed0 must be deterministic: two emitted compilers are byte-identical.
"$SEED0" compiler/seedc.sd -- compiler/seedc.sd "$TMP/gen2a" macos-arm64 \
  >"$TMP/stage.log" 2>&1 || fail "seed0 did not emit gen2a"
"$SEED0" compiler/seedc.sd -- compiler/seedc.sd "$TMP/gen2b" macos-arm64 \
  >"$TMP/stage.log" 2>&1 || fail "seed0 did not emit gen2b"
file "$TMP/gen2a" | grep -q 'Mach-O 64-bit executable arm64' \
  || fail "gen2a is not an arm64 Mach-O"
cmp -s "$TMP/gen2a" "$TMP/gen2b" \
  || fail "seed0 emitted two different compilers"

sign "$TMP/gen2a" "$TMP/gen2"
"$TMP/gen2" --check compiler/seedc.sd >"$TMP/check.log" 2>&1 \
  || { sed 's/^/  /' "$TMP/check.log" >&2; fail "gen2 --check failed"; }

# gen2 must be deterministic.
emit "$TMP/gen2" "$TMP/gen3a"
emit "$TMP/gen2" "$TMP/gen3b"
cmp -s "$TMP/gen3a" "$TMP/gen3b" \
  || fail "gen2 emitted two different compilers"

# Fixed point: gen3 must reproduce itself byte-for-byte.
sign "$TMP/gen3a" "$TMP/gen3run"
emit "$TMP/gen3run" "$TMP/gen4"
cmp -s "$TMP/gen3a" "$TMP/gen4" \
  || fail "gen3 and gen4 differ (the self-host is not a fixed point)"

# The fixed point must still emit a working, deterministic hello.
"$TMP/gen3run" examples/01_hello.sd "$TMP/hello1" macos-arm64 \
  >"$TMP/stage.log" 2>&1 || fail "gen3 did not emit hello1"
"$TMP/gen3run" examples/01_hello.sd "$TMP/hello2" macos-arm64 \
  >"$TMP/stage.log" 2>&1 || fail "gen3 did not emit hello2"
file "$TMP/hello1" | grep -q 'Mach-O 64-bit executable arm64' \
  || fail "hello1 is not an arm64 Mach-O"
cmp -s "$TMP/hello1" "$TMP/hello2" \
  || fail "gen3 emitted two different hello images"
sign "$TMP/hello1" "$TMP/hello"
"$TMP/hello" >"$TMP/hello.out" 2>"$TMP/hello.err"
hello_rc=$?
if [ "$hello_rc" -ne 0 ]; then
  echo "  hello exit=$hello_rc" >&2
  fail "the self-hosted hello did not run"
fi
cmp -s examples/01_hello.out "$TMP/hello.out" \
  || fail "the self-hosted hello output differs"

echo "macos-arm64-selfhost: ok (seed0 -> gen2 -> gen3 -> gen4, fixed point, 01_hello)"
