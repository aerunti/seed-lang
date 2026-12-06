#!/usr/bin/env bash
# N9 P5 — semantic-checker corpus gate (Seed checker, no Python).
#   seed0 compiles seedc.sd (S1). S1 --check must accept every positive
#   (no false rejection), refuse every negative with a 'seedc:' diagnostic,
#   and check seedc.sd itself. Then a negative control rebuilds S1 from a
#   mutated seedc.sd whose checker call can never fire and requires the
#   probes below to be ACCEPTED: a gate that cannot notice a disabled
#   checker is not a gate.
# Env: CC, STAGE0_CFLAGS, COMPILER_CORPUS, SEED_TEST_* timeouts.
set -u
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/timeout.sh"
CC_BIN="${CC:-cc}"
STAGE0_CFLAGS="${STAGE0_CFLAGS:--std=c11 -O2 -Wall -Wextra}"
COMPILE_TIMEOUT="${SEED_TEST_COMPILE_TIMEOUT:-120}"
SELF_TIMEOUT="${SEED_TEST_SELF_TIMEOUT:-900}"
SEEDC="$ROOT/compiler/seedc.sd"
if ! TMP="$(mktemp -d)"; then
  echo "checkgate: failed to create temporary directory" >&2
  exit 1
fi
trap 'rm -rf "$TMP"' EXIT

fail() { echo "checkgate: FAIL — $1" >&2; exit 1; }

CORPUS="${COMPILER_CORPUS:-hello arith control recursion struct structfields globals globallist globalcont byteswrite readfile escapes logica lacos bits paramcont paramstruct retstruct appendbytes buf buf_big bytesview list list_big liststr liststruct str map conv refparam refnested refextra pushcall mapbig map256 manylocal shortcircuit bytes_slice bytes_slice_min listparam_lit rune rune8 f64 f64print mapcopy map400 mapref mapsix mapdobre bool_values bool_string token_compare bool_struct ref_struct_fields ref_struct_assign ref_struct_extra bool_conditions global_string_reassign global_string_ref global_int_ref return_local_struct return_local_struct_list return_local_two_lists struct_nested_calls buf_over bytes_value_copy call_list_element_ok call_order_extra container_value_args global_container_args list_over liststruct_over map_extra_arg f64_store bytes_arg_computed}"
PROBES="builtin_push_missing_ref_bad if_int_bad struct_unknown map_key_type_bad join_twice task_copy spawn_global par_shared_write neg_ptr_unsafe ptr_outside_with_flag unsafe_outside unsafe_fn_call_without_block par_unsafe par_unsafe_direct par_unsafe_function par_unsafe_indirect par_recursive_unsafe_effect par_spawn_unsafe par_ptr_index_indirect par_ref_call"

echo "checkgate: building seed0 and S1 (no Python in this gate)"
$CC_BIN $STAGE0_CFLAGS -I "$ROOT/bootstrap" "$ROOT"/bootstrap/*.c -o "$TMP/seed0" \
  2>"$TMP/stage0.err" || { sed 's/^/  /' "$TMP/stage0.err"; fail "stage-0 build failed"; }
timeout "$SELF_TIMEOUT" "$TMP/seed0" "$SEEDC" -- "$SEEDC" "$TMP/S1" \
  2>"$TMP/s1.err" || { sed 's/^/  /' "$TMP/s1.err"; fail "seed0 did not produce S1"; }
chmod +x "$TMP/S1"

echo "checkgate: positives must pass --check (no false rejections)"
pos=0
for name in $CORPUS; do
  timeout "$COMPILE_TIMEOUT" "$TMP/S1" --check "$ROOT/tests/compiler/$name.sd" \
    >/dev/null 2>"$TMP/pos.err"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    [ "$rc" -eq 124 ] && fail "timeout checking $name"
    sed 's/^/  /' "$TMP/pos.err"
    fail "positive $name was rejected (rc=$rc)"
  fi
  pos=$((pos + 1))
done

echo "checkgate: negatives must be refused with a diagnostic"
[ -s "$ROOT/tests/compiler/negative_cases.txt" ] || fail "empty negative corpus"
neg=0
for nf in negative_cases.txt negative_check_cases.txt; do
while IFS= read -r name; do
  out="$TMP/negative.elf"
  rm -f "$out"
  timeout "$COMPILE_TIMEOUT" "$TMP/S1" --check "$ROOT/tests/compiler/$name.sd" \
    >/dev/null 2>"$TMP/neg.err"
  rc=$?
  if [ "$rc" -eq 0 ] || [ "$rc" -eq 124 ] || [ "$rc" -gt 128 ] ||
     ! grep -q 'seedc:' "$TMP/neg.err"; then
    sed 's/^/  /' "$TMP/neg.err"
    fail "negative $name was not refused cleanly (rc=$rc)"
  fi
  neg=$((neg + 1))
done < "$ROOT/tests/compiler/$nf"
done

echo "checkgate: seedc.sd must pass its own checker"
timeout "$SELF_TIMEOUT" "$TMP/S1" --check "$SEEDC" >/dev/null 2>"$TMP/self.err" \
  || { sed 's/^/  /' "$TMP/self.err"; fail "the checker rejects its own compiler"; }

echo "checkgate: negative control — check_all call removed"
# The guard still returns before emission; only the checker body is gone.
# A probe accepted here but refused above proves the gate exercises the
# checker, not the parser or the emitter.
# Since the M2 split the call site lives in one module of the seedc
# closure (checker.sd); the control rebuilds the whole unit directory with
# only the call mutated.
hits=()
for f in "$ROOT"/compiler/*.sd; do
  n=$(grep -c '^  check_all(ref nodes, ref fns);$' "$f" || true)
  [ "$n" -gt 0 ] && hits+=("$f")
done
[ "${#hits[@]}" -eq 1 ] \
  || fail "the checker call site is not exactly one line across the seedc modules"
mkdir -p "$TMP/compiler"
cp "$ROOT"/compiler/*.sd "$TMP/compiler/"
sed -i 's/^  check_all(ref nodes, ref fns);$/  len(g_ck_fn);/' \
  "$TMP/compiler/$(basename "${hits[0]}")"
timeout "$SELF_TIMEOUT" "$TMP/seed0" "$TMP/compiler/seedc.sd" -- "$TMP/compiler/seedc.sd" "$TMP/S1c" \
  2>"$TMP/s1c.err" || { sed 's/^/  /' "$TMP/s1c.err"; fail "control compiler build failed"; }
chmod +x "$TMP/S1c"
for name in $PROBES; do
  timeout "$COMPILE_TIMEOUT" "$TMP/S1c" --check "$ROOT/tests/compiler/$name.sd" \
    >/dev/null 2>"$TMP/ctrl.err"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    sed 's/^/  /' "$TMP/ctrl.err"
    fail "control (checker disabled) still refuses $name — the gate proves nothing"
  fi
done

# shellcheck source=../../tools/seed_units.sh
. "$ROOT/tools/seed_units.sh"
echo "provenance: seedc modules sha256=$( {
  for u in $(seed_units "$(dirname "$SEEDC")" "$(basename "$SEEDC")"); do
    cat "$(dirname "$SEEDC")/$u"
  done
} | sha256sum | cut -d' ' -f1)"
echo "provenance: cc=$CC_BIN flags=$STAGE0_CFLAGS platform=$(uname -srm)"
echo "checkgate: ok ($pos positives accepted, $neg negatives refused, self-check, negative control)"
