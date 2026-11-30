#!/usr/bin/env bash
# macos_x86_64_smoke.sh - M5 gate for the compiler-owned Darwin x86-64 image.
#
# Requires macOS. On Apple Silicon the binaries run through Rosetta 2; on an
# Intel Mac they run natively. This is the core subset only: hello, ints,
# control, calls, structs, fixed arrays, buffers, mem_live and strings. Files,
# sockets, tasks, FFI and args() are refused by the target.
set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT" || exit 1

if [ "$(uname -s)" != "Darwin" ]; then
  echo "macos-x86-64-smoke: skipped (requires macOS)"
  exit 0
fi
if [ "$(uname -m)" = "arm64" ]; then
  if ! arch -x86_64 /usr/bin/true >/dev/null 2>&1; then
    echo "macos-x86-64-smoke: skipped (requires Rosetta 2 on Apple Silicon)"
    exit 0
  fi
fi
for tool in file otool codesign; do
  command -v "$tool" >/dev/null 2>&1 || {
    echo "macos-x86-64-smoke: $tool is required" >&2
    exit 1
  }
done

TMP=$(mktemp -d "${TMPDIR:-/tmp}/seed-m5.XXXXXX") || exit 1
trap 'rm -rf "$TMP"' EXIT

if ! make -C bootstrap seed0 >"$TMP/bootstrap.log" 2>&1; then
  echo "macos-x86-64-smoke: bootstrap failed" >&2
  sed 's/^/  /' "$TMP/bootstrap.log" >&2
  exit 1
fi
SEED0="$ROOT/bootstrap/seed0"

fail() {
  echo "macos-x86-64-smoke: FAIL - $1" >&2
  if [ -f "$TMP/compile.log" ]; then sed 's/^/  /' "$TMP/compile.log" >&2; fi
  if [ -f "$TMP/run.err" ]; then sed 's/^/  /' "$TMP/run.err" >&2; fi
  exit 1
}

run_example() {
  name=$1
  "$SEED0" compiler/seedc.sd -- "examples/$name.sd" "$TMP/$name" macos-x86-64 \
    >"$TMP/compile.log" 2>&1 || fail "$name did not compile"
  file "$TMP/$name" | grep -q 'Mach-O 64-bit executable x86_64' \
    || fail "$name is not an x86-64 Mach-O"
  otool -l "$TMP/$name" | grep -q 'LC_MAIN' \
    || fail "$name has no LC_MAIN"
  otool -l "$TMP/$name" | grep -q '/usr/lib/libSystem.B.dylib' \
    || fail "$name does not load libSystem"
  otool -l "$TMP/$name" | grep -q 'LC_CODE_SIGNATURE' \
    || fail "$name has no in-writer LC_CODE_SIGNATURE"
  codesign -v "$TMP/$name" >"$TMP/codesign.log" 2>&1 \
    || fail "$name signature is invalid"
  chmod +x "$TMP/$name" || fail "chmod $name failed"
  "$TMP/$name" >"$TMP/run.out" 2>"$TMP/run.err" || fail "$name did not run"
  cmp -s "examples/$name.out" "$TMP/run.out" || {
    echo "macos-x86-64-smoke: expected:" >&2
    sed 's/^/  /' "examples/$name.out" >&2
    echo "macos-x86-64-smoke: got:" >&2
    sed 's/^/  /' "$TMP/run.out" >&2
    fail "$name output differs"
  }
}

run_example 01_hello
run_example 02_fib
run_example 03_structs
run_example 04_memory_scope
run_example 08_arrays
run_example 09_strings

# The checker path and a runtime refusal share the front end with the writer.
"$SEED0" compiler/seedc.sd -- --check examples/01_hello.sd \
  >"$TMP/check.log" 2>&1 || fail "the checker path regressed"

cat >"$TMP/refuse.sd" <<'EOF'
fn main() {
  let f = open("x", "r");
}
EOF
if "$SEED0" compiler/seedc.sd -- "$TMP/refuse.sd" "$TMP/refuse" macos-x86-64 \
   >"$TMP/refuse.log" 2>&1; then
  fail "open() was accepted on macos-x86-64"
fi
grep -q 'not available' "$TMP/refuse.log" \
  || fail "the macOS x86-64 refusal message is missing"

cat >"$TMP/refuse_args.sd" <<'EOF'
fn main() {
  let a = args();
}
EOF
if "$SEED0" compiler/seedc.sd -- "$TMP/refuse_args.sd" "$TMP/refuse_args" macos-x86-64 \
   >"$TMP/refuse_args.log" 2>&1; then
  fail "args() was accepted on macos-x86-64"
fi
grep -q "args" "$TMP/refuse_args.log" \
  || fail "the macOS x86-64 args refusal is missing"

echo "macos-x86-64-smoke: ok (01_hello, 02_fib, 03_structs, 04_memory_scope, 08_arrays, 09_strings, load commands, in-writer signature, checker, out-of-scope refusals)"
