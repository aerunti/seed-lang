#!/usr/bin/env bash
# compiler — self-host: the native compiler (built from this tree) compiles
# seedc.sd; the result compiles itself again to a byte-identical fixed point.
# The corpus outputs are compared against the reviewed goldens in
# tests/compiler/goldens/ (N9 P6: goldens replaced the interpreter as the
# execution oracle) and against seed0's compiles; step 6 runs the cold
# chain (cc -> seed0 -> S1 -> S2 -> S3) that needs no Python at all, and
# step 7 gates the Seed-side semantic checker (checkgate.sh, N9 P5).
set -u
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/timeout.sh"

COMPILE_TIMEOUT="${SEED_TEST_COMPILE_TIMEOUT:-120}"
SELF_TIMEOUT="${SEED_TEST_SELF_TIMEOUT:-1800}"
RUN_TIMEOUT="${SEED_TEST_RUN_TIMEOUT:-30}"
if ! TMP="$(mktemp -d)"; then
  echo "compiler-selfhost: failed to create temporary directory" >&2
  exit 1
fi
trap 'rm -rf "$TMP"' EXIT

SEEDC="$ROOT/compiler/seedc.sd"
NATIVE="$TMP/seedc_native"

# stage-0 cocoon (N9 P3): seedc under seed0 is the reference compilation
# path from here on — the Python interpreter of Seed programs no longer
# appears in steps 4b/5, and step 6 proves the cold chain needs no Python.
STAGE0="${SEED0:-$ROOT/bootstrap/seed0}"
if [ ! -x "$STAGE0" ]; then
  STAGE0="$TMP/seed0"
  if ! "${CC:-cc}" -std=c11 -O2 -Wall -Wextra -I "$ROOT/bootstrap" \
       "$ROOT"/bootstrap/*.c -o "$STAGE0" 2>"$TMP/stage0.err"; then
    echo "compiler-selfhost: FAIL — the stage-0 (seed0) build failed:"
    sed 's/^/  /' "$TMP/stage0.err"
    exit 1
  fi
fi

echo "compiler-selfhost: step 1 — seedc is built from this tree (cold chain cc -> seed0 -> S1 on cache miss, or a cache entry whose key binds exactly these bytes)"
# tools/seed/seedbuild.sd caches by sha256 over source + compiler + stage-0 +
# C toolchain (no Python-side parts), and a miss compiles through the
# validated native compiler of the chain. Step 4b below re-checks the
# stage-0 compilation against the native one on the whole corpus, so a hit
# cannot silently replace that proof.
(cd "$ROOT" && timeout "$SELF_TIMEOUT" "$STAGE0" tools/seed/seedbuild.sd -- build \
        "$SEEDC" --out "$NATIVE" 2>"$TMP/self.err")
rc=$?
if [ "$rc" -ne 0 ]; then
  if [ "$rc" -eq 124 ]; then
    echo "compiler-selfhost: FAIL — initial compilation exceeded timeout (rc=$rc):"
  else
    echo "compiler-selfhost: FAIL — the compiler could not compile itself (rc=$rc):"
  fi
  sed 's/^/  /' "$TMP/self.err"
  echo "compiler-selfhost: see docs/DEVELOPMENT.md for build and verification commands"
  exit 1
fi
chmod +x "$NATIVE"

echo "compiler-selfhost: step 2 — the generated binary compiles the corpus"
fail=0
CORPUS="${COMPILER_CORPUS:-hello arith control recursion struct structfields globals globallist globalcont byteswrite readfile escapes logica lacos bits paramcont paramstruct retstruct appendbytes buf buf_big bytesview list list_big liststr liststruct str map conv refparam refnested refextra pushcall mapbig map256 manylocal shortcircuit bytes_slice bytes_slice_min listparam_lit rune rune8 f64 f64print mapcopy map400 mapref mapsix mapdobre bool_values bool_string token_compare bool_struct ref_struct_fields ref_struct_assign ref_struct_extra bool_conditions global_string_reassign global_string_ref global_int_ref return_local_struct return_local_struct_list return_local_two_lists struct_nested_calls buf_over bytes_value_copy call_list_element_ok call_order_extra container_value_args global_container_args list_over liststruct_over map_extra_arg f64_store bytes_arg_computed}"
for name in $CORPUS; do
  src="$ROOT/tests/compiler/$name.sd"
  if ! timeout "$COMPILE_TIMEOUT" "$NATIVE" "$src" "$TMP/$name.elf" 2>"$TMP/$name.err"; then
    echo "FAIL $name: seedc_native refused"; sed 's/^/  /' "$TMP/$name.err"
    fail=1; continue
  fi
  chmod +x "$TMP/$name.elf"
  if [ ! -f "$ROOT/tests/compiler/goldens/$name.out" ]; then
    echo "FAIL $name: golden missing"; fail=1; continue
  fi
  (cd "$TMP" && timeout "$RUN_TIMEOUT" "$TMP/$name.elf") >"$TMP/$name.got" 2>/dev/null
  got_exit=$?
  if [ "$got_exit" -ne 0 ]; then
    echo "FAIL $name: exit native=$got_exit"; fail=1
  fi
  if ! cmp -s "$ROOT/tests/compiler/goldens/$name.out" "$TMP/$name.got"; then
    echo "FAIL $name: divergent output (vs golden)"; fail=1
  fi
done
[ "$fail" -ne 0 ] && { echo "compiler-selfhost: FAIL"; exit 1; }

# Step 3 (R9, fixed point): the generated binary compiles its own source again.
# The second stage must be a compiler that works the same.
echo "compiler-selfhost: step 3 — fixed point: seedc_native compiles seedc.sd"
timeout "$SELF_TIMEOUT" "$NATIVE" "$SEEDC" "$TMP/seedc2" 2>"$TMP/self2.err"
rc=$?
if [ "$rc" -ne 0 ]; then
  echo "compiler-selfhost: FAIL — the binary does not compile its own source (rc=$rc):"
  sed 's/^/  /' "$TMP/self2.err"
  exit 1
fi
chmod +x "$TMP/seedc2"
echo "compiler-selfhost: checking the negative corpus in both native stages"
[ -s "$ROOT/tests/compiler/negative_cases.txt" ] || { echo "compiler-selfhost: FAIL empty negative corpus"; exit 1; }
for compiler in "$NATIVE" "$TMP/seedc2"; do
  while IFS= read -r name; do
    out="$TMP/negative.elf"
    rm -f "$out"
    timeout "$COMPILE_TIMEOUT" "$compiler" \
      "$ROOT/tests/compiler/$name.sd" "$out" 2>"$TMP/negative.err"
    rc=$?
    if [ "$rc" -eq 0 ] || [ "$rc" -eq 124 ] || [ "$rc" -gt 128 ] ||
       [ -e "$out" ] || ! grep -q 'seedc:' "$TMP/negative.err"; then
      echo "compiler-selfhost: FAIL — $compiler did not refuse $name correctly (rc=$rc)"
      cat "$TMP/negative.err"
      exit 1
    fi
    if [ "$name" = bytes_ref_reassign_bad ] &&
       ! grep -q 'reassignment of bytes ref parameter not supported' "$TMP/negative.err"; then
      echo "compiler-selfhost: FAIL — $compiler did not refuse ref bytes with the expected diagnostic"
      cat "$TMP/negative.err"
      exit 1
    fi
  done < "$ROOT/tests/compiler/negative_cases.txt"
done
CORPUS="${COMPILER_CORPUS:-hello arith control recursion struct structfields globals globallist globalcont byteswrite readfile escapes logica lacos bits paramcont paramstruct retstruct appendbytes buf buf_big bytesview list list_big liststr liststruct str map conv refparam refnested refextra pushcall mapbig map256 manylocal shortcircuit bytes_slice bytes_slice_min listparam_lit rune rune8 f64 f64print mapcopy map400 mapref mapsix mapdobre bool_values bool_string token_compare bool_struct ref_struct_fields ref_struct_assign ref_struct_extra bool_conditions global_string_reassign global_string_ref global_int_ref return_local_struct return_local_struct_list return_local_two_lists struct_nested_calls buf_over bytes_value_copy call_list_element_ok call_order_extra container_value_args global_container_args list_over liststruct_over map_extra_arg f64_store bytes_arg_computed}"
for name in $CORPUS; do
  src="$ROOT/tests/compiler/$name.sd"
  if ! timeout "$COMPILE_TIMEOUT" "$TMP/seedc2" "$src" "$TMP/2-$name.elf" 2>"$TMP/2-$name.err"; then
    echo "FAIL $name: seedc2 (fixed point) refused"
    sed 's/^/  /' "$TMP/2-$name.err"
    fail=1; continue
  fi
  chmod +x "$TMP/2-$name.elf"
  if [ ! -f "$ROOT/tests/compiler/goldens/$name.out" ]; then
    echo "FAIL $name: golden missing"; fail=1; continue
  fi
  (cd "$TMP" && timeout "$RUN_TIMEOUT" "$TMP/2-$name.elf") >"$TMP/2-$name.got" 2>/dev/null
  got_exit=$?
  if [ "$got_exit" -ne 0 ]; then
    echo "FAIL $name: exit seedc2=$got_exit"; fail=1
  fi
  cmp -s "$ROOT/tests/compiler/goldens/$name.out" "$TMP/2-$name.got" ||
    { echo "FAIL $name: seedc2 (fixed point) divergent output (vs golden)"; fail=1; }
done
[ "$fail" -ne 0 ] && { echo "compiler-selfhost: FAIL (fixed point)"; exit 1; }

# Step 4 (R9): third generation and BYTE BY BYTE comparison between generations.
echo "compiler-selfhost: step 4 — byte-identical fixed point: seedc2 compiles seedc.sd"
timeout "$SELF_TIMEOUT" "$TMP/seedc2" "$SEEDC" "$TMP/seedc3" 2>"$TMP/self3.err"
rc=$?
if [ "$rc" -ne 0 ]; then
  echo "compiler-selfhost: FAIL — seedc2 does not compile its own source (rc=$rc):"
  sed 's/^/  /' "$TMP/self3.err"
  exit 1
fi
chmod +x "$TMP/seedc3"
if cmp -s "$TMP/seedc2" "$TMP/seedc3"; then
  echo "compiler-selfhost: byte-identical fixed point (seedc2 == seedc3)"
else
  echo "compiler-selfhost: WARNING — seedc2 and seedc3 differ in bytes:"
  cmp -l "$TMP/seedc2" "$TMP/seedc3" | head -5
  echo "  (R9 accepts recording the divergence, but it must stay pinned)"
  echo "compiler-selfhost: FAIL (fixed point is not byte-identical)"; exit 1
fi

echo "compiler-selfhost: step 4b — stage-0 (seed0) and native emit the same ELF on the corpus"
[ "$fail" -ne 0 ] && { echo "compiler-selfhost: FAIL"; exit 1; }
for name in $CORPUS; do
  src="$ROOT/tests/compiler/$name.sd"
  if ! ( cd "$ROOT" && timeout "$COMPILE_TIMEOUT" "$STAGE0" "$SEEDC" \
      -- "$src" "$TMP/4b-$name.elf" ) >/dev/null 2>&1; then
    echo "compiler-selfhost: FAIL $name: stage-0 compiler failed"
    fail=1
    continue
  fi
  if ! cmp -s "$TMP/4b-$name.elf" "$TMP/$name.elf"; then
    echo "compiler-selfhost: FAIL $name: ELF from stage-0 != ELF from native"
    fail=1
  fi
done
[ "$fail" -ne 0 ] && { echo "compiler-selfhost: FAIL"; exit 1; }
echo "  ok   whole corpus: stage-0 == native (byte by byte)"

echo "compiler-selfhost: step 5 — stage-0 and native emit the same binary"
if ! ( cd "$ROOT" && timeout "$COMPILE_TIMEOUT" "$STAGE0" "$SEEDC" \
        -- "$ROOT/tests/compiler/hello.sd" "$TMP/5-stage0.elf" ) \
        >/dev/null 2>&1; then
  echo "compiler-selfhost: FAIL stage-0 did not compile hello"; fail=1
elif [ "$fail" -eq 0 ]; then
  if ! cmp -s "$TMP/5-stage0.elf" "$TMP/2-hello.elf"; then
    echo "compiler-selfhost: FAIL stage-0 and native diverge on the emitted hello"
    ls -l "$TMP/5-stage0.elf" "$TMP/2-hello.elf" | awk '{print "  ", $5, $9}'
    fail=1
  else
    echo "  ok   hello: stage-0 == native (byte by byte)"
  fi
fi

echo "compiler-selfhost: step 5b — LIR parity (N10 L2): every layer's dump equals the oracle golden"
lir_src="$ROOT/tests/compiler/lir3.sd"
lir_gold="$ROOT/tests/compiler/goldens/lir3.oracle.dump"
timeout "$COMPILE_TIMEOUT" "$NATIVE" "$lir_src" "$TMP/5b-native.elf" lir >"$TMP/5b-native.dump" 2>"$TMP/5b-native.err" \
  || { echo "compiler-selfhost: FAIL 5b — native dump compile"; cat "$TMP/5b-native.err"; fail=1; }
timeout "$COMPILE_TIMEOUT" "$TMP/seedc2" "$lir_src" "$TMP/5b-s2.elf" lir >"$TMP/5b-s2.dump" 2>"$TMP/5b-s2.err" \
  || { echo "compiler-selfhost: FAIL 5b — fixed-point dump compile"; cat "$TMP/5b-s2.err"; fail=1; }
( cd "$ROOT" && timeout "$COMPILE_TIMEOUT" "$STAGE0" "$SEEDC" \
      -- "$lir_src" "$TMP/5b-s0.elf" lir ) >"$TMP/5b-s0.dump" 2>"$TMP/5b-s0.err" \
  || { echo "compiler-selfhost: FAIL 5b — stage-0 dump compile"; cat "$TMP/5b-s0.err"; fail=1; }
for d in 5b-native 5b-s2 5b-s0; do
  cmp -s "$lir_gold" "$TMP/$d.dump" \
    || { echo "compiler-selfhost: FAIL — $d LIR dump != oracle golden"; diff -u "$lir_gold" "$TMP/$d.dump" | head -12; fail=1; }
done
[ "$fail" -ne 0 ] && { echo "compiler-selfhost: FAIL"; exit 1; }
echo "  ok   LIR dump: oracle golden == native == fixed point == stage-0"

echo "compiler-selfhost: step 6 — cold chain without Python: cc -> seed0 -> S1 -> S2 -> S3 (Milestone A)"
if ! bash "$ROOT/tests/compiler/coldchain.sh"; then
  echo "compiler-selfhost: FAIL — the cold bootstrap chain did not complete"
  exit 1
fi

echo "compiler-selfhost: step 7 — semantic checker in Seed (N9 P5): corpus + self-check + negative control"
if ! bash "$ROOT/tests/compiler/checkgate.sh"; then
  echo "compiler-selfhost: FAIL — the Seed-side checker gate did not complete"
  exit 1
fi

if [ "$fail" -ne 0 ]; then
  echo "compiler-selfhost: FAIL"
  exit 1
fi
echo "compiler-selfhost: ok (self-host + byte-identical fixed point + stage-0 == native + LIR parity + cold chain Milestone A + Seed checker gate)"
