#!/usr/bin/env bash
# Pairwise feature intersections. The corpus tests each feature on its own, and
# the bugs of 2026-11-12 all lived in the combinations:
#   match x ref enum, str x concat, bytes x index/slice, int x empty,
#   container x global, List x field x for, Result x ?
# Each case is a program plus its exact expected output; every one must compile,
# run and match. A new intersection is one file pair, no code.
set -u
set -o pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CC="${CC:-cc}"
COMPILE_TIMEOUT="${SEED_TEST_COMPILE_TIMEOUT:-120}"
CASE_TIMEOUT="${SEED_TEST_CASE_TIMEOUT:-30}"
if ! TMP="$(mktemp -d)"; then
  echo "intersections: cannot create a temporary directory" >&2
  exit 1
fi
trap 'rm -rf "$TMP"' EXIT
. "$ROOT/tests/lib/prebuilt.sh"

if prebuilt_seedc; then
  echo "intersections: using prebuilt compiler"
else
  echo "intersections: building the compiler from the cold chain"
  if ! "$CC" -std=c11 -O2 -I "$ROOT/bootstrap" "$ROOT"/bootstrap/*.c \
       -o "$TMP/seed0" 2>"$TMP/stage0.err"; then
    echo "intersections: FAIL — stage-0 build failed" >&2
    sed 's/^/  /' "$TMP/stage0.err" >&2
    exit 1
  fi
  if ! (cd "$ROOT" && timeout 600 "$TMP/seed0" compiler/seedc.sd -- \
         compiler/seedc.sd "$TMP/seedc") 2>"$TMP/self.err"; then
    echo "intersections: FAIL — seedc did not compile under seed0" >&2
    sed 's/^/  /' "$TMP/self.err" >&2
    exit 1
  fi
  chmod +x "$TMP/seedc"
fi

pass=0
fail=0
skip=0
for src in "$ROOT"/tests/intersections/*.sd; do
  name="$(basename "$src" .sd)"
  if [ "${SEED_TEST_TARGET:-}" = "macos-arm64" ] &&
     { [ "$name" = "function_value" ] || [ "$name" = "closure_capture" ]; }; then
    echo "SKIP $name (function values/closures are x86-64-only and refused by design)"
    skip=$((skip + 1))
    continue
  fi
  golden="$ROOT/tests/intersections/$name.out"
  wd="$TMP/$name"
  mkdir -p "$wd"
  if ! timeout "$COMPILE_TIMEOUT" "$TMP/seedc" "$src" "$wd/prog.elf" 2>"$wd/compile.err"; then
    echo "FAIL $name (compile): $(cat "$wd/compile.err")"
    fail=$((fail + 1))
    continue
  fi
  chmod +x "$wd/prog.elf"
  rc=0
  (cd "$wd" && timeout "$CASE_TIMEOUT" ./prog.elf) >"$wd/stdout.txt" 2>"$wd/stderr.txt" || rc=$?
  if [ "$rc" -ne 0 ]; then
    echo "FAIL $name (run, exit $rc): $(cat "$wd/stderr.txt")"
    fail=$((fail + 1))
    continue
  fi
  if ! cmp -s "$golden" "$wd/stdout.txt"; then
    echo "FAIL $name (output)"
    echo "  expected: $(tr '\n' ' ' < "$golden")"
    echo "  got:      $(tr '\n' ' ' < "$wd/stdout.txt")"
    fail=$((fail + 1))
    continue
  fi
  pass=$((pass + 1))
done

echo "intersections: pass=$pass fail=$fail skip=$skip"
[ "$fail" -eq 0 ] || { echo "intersections: FAIL"; exit 1; }
echo "intersections: ok ($pass pairwise cases, $skip platform skips)"
