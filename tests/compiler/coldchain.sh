#!/usr/bin/env bash
# N9 P3 — cold bootstrap chain, Milestone A: no Python anywhere in it.
#   cc -> seed0 -> S1 -> S2 -> S3; S2 and S3 must be byte-identical.
#   Then the full compiler corpus (75 positive + 95 negative) is compiled through
#   the chain's fixed-point compiler: positives must build and run; negatives
#   must be refused with a diagnostic (a crash, a timeout or a partial
#   artifact is not a rejection).
# The provenance (source hashes, C compiler, flags, platform, policy,
# per-stage times) is recorded even when the artifacts themselves are in a
# throwaway directory.
# Env: CC, STAGE0_CFLAGS, COMPILER_CORPUS, SEED_TEST_* timeouts,
#      SEED_COLDCHAIN_DIR (keep artifacts + provenance there; default: temp).
set -u
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/timeout.sh"
CC_BIN="${CC:-cc}"
STAGE0_CFLAGS="${STAGE0_CFLAGS:--std=c11 -O2 -Wall -Wextra}"
COMPILE_TIMEOUT="${SEED_TEST_COMPILE_TIMEOUT:-120}"
SELF_TIMEOUT="${SEED_TEST_SELF_TIMEOUT:-900}"
RUN_TIMEOUT="${SEED_TEST_RUN_TIMEOUT:-30}"
POLICY="seed0 bootstrap subset v1 (docs/DEVELOPMENT.md, revision 2026-11-08)"
SEEDC="$ROOT/compiler/seedc.sd"
if ! TMP="$(mktemp -d)"; then
  echo "coldchain: failed to create temporary directory" >&2
  exit 1
fi
trap 'rm -rf "$TMP"' EXIT
OUT="${SEED_COLDCHAIN_DIR:-$TMP}"
mkdir -p "$OUT" || { echo "coldchain: cannot create $OUT" >&2; exit 1; }

fail() { echo "coldchain: FAIL — $1" >&2; exit 1; }
now_ms() { echo $(( $(date +%s%N) / 1000000 )); }

echo "coldchain: stage cc — building seed0 with $CC_BIN"
t0=$(now_ms)
$CC_BIN $STAGE0_CFLAGS -I "$ROOT/bootstrap" "$ROOT"/bootstrap/*.c -o "$TMP/seed0" \
  2>"$TMP/stage0.err" || { sed 's/^/  /' "$TMP/stage0.err"; fail "stage-0 build failed"; }
T_SEED0_BUILD=$(( $(now_ms) - t0 ))
[ -x "$TMP/seed0" ] || fail "seed0 was not produced"

echo "coldchain: stage seed0 — seed0 runs seedc.sd to compile seedc.sd (S1)"
t0=$(now_ms)
timeout "$SELF_TIMEOUT" "$TMP/seed0" "$SEEDC" -- "$SEEDC" "$TMP/S1" 2>"$TMP/s1.err" \
  || { sed 's/^/  /' "$TMP/s1.err"; fail "seed0 did not produce S1"; }
chmod +x "$TMP/S1"
T_S1=$(( $(now_ms) - t0 ))

echo "coldchain: stage S1 — S1 compiles seedc.sd (S2)"
t0=$(now_ms)
timeout "$SELF_TIMEOUT" "$TMP/S1" "$SEEDC" "$TMP/S2" 2>"$TMP/s2.err" \
  || { sed 's/^/  /' "$TMP/s2.err"; fail "S1 did not compile seedc.sd"; }
chmod +x "$TMP/S2"
T_S2=$(( $(now_ms) - t0 ))

echo "coldchain: stage S2 — S2 compiles seedc.sd (S3), fixed point must be byte-identical"
t0=$(now_ms)
timeout "$SELF_TIMEOUT" "$TMP/S2" "$SEEDC" "$TMP/S3" 2>"$TMP/s3.err" \
  || { sed 's/^/  /' "$TMP/s3.err"; fail "S2 did not compile seedc.sd"; }
chmod +x "$TMP/S3"
T_S3=$(( $(now_ms) - t0 ))
cmp -s "$TMP/S2" "$TMP/S3" || { cmp -l "$TMP/S2" "$TMP/S3" | head -5; \
  fail "S2 and S3 differ in bytes (no fixed point)"; }
echo "coldchain: fixed point S2 == S3 (byte-identical, $(wc -c < "$TMP/S3") bytes)"

CHAIN="$(cat <<EOF
c-compiler: $CC_BIN
c-compiler-version: $($CC_BIN --version 2>/dev/null | head -1)
c-flags: $STAGE0_CFLAGS
platform: $(uname -a)
EOF
)"

# ---------------------------------------------------------------- positives
CORPUS="${COMPILER_CORPUS:-hello arith control recursion struct structfields globals globallist globalcont byteswrite readfile escapes logica lacos bits paramcont paramstruct retstruct appendbytes buf buf_big bytesview list list_big liststr liststruct str map conv refparam refnested refextra pushcall mapbig map256 manylocal shortcircuit bytes_slice bytes_slice_min listparam_lit rune rune8 f64 f64print mapcopy map400 mapref mapsix mapdobre bool_values bool_string token_compare bool_struct ref_struct_fields ref_struct_assign ref_struct_extra bool_conditions global_string_reassign global_string_ref global_int_ref return_local_struct return_local_struct_list return_local_two_lists struct_nested_calls buf_over bytes_value_copy call_list_element_ok call_order_extra container_value_args global_container_args list_over liststruct_over map_extra_arg f64_store bytes_arg_computed}"
echo "coldchain: positives — the compiler corpus compiled and run through S3"
t0=$(now_ms)
pos=0
for name in $CORPUS; do
  src="$ROOT/tests/compiler/$name.sd"
  [ -f "$src" ] || fail "positive $name: source missing"
  timeout "$COMPILE_TIMEOUT" "$TMP/S3" "$src" "$TMP/pos.elf" 2>"$TMP/pos.err" \
    || { sed 's/^/  /' "$TMP/pos.err"; fail "positive $name: S3 refused it"; }
  chmod +x "$TMP/pos.elf"
  # the fixed-point stages are the same bytes, but check emission anyway
  timeout "$COMPILE_TIMEOUT" "$TMP/S2" "$src" "$TMP/pos2.elf" 2>/dev/null \
    || fail "positive $name: S2 refused it"
  cmp -s "$TMP/pos2.elf" "$TMP/pos.elf" || fail "positive $name: S2/S3 emit different ELFs"
  (cd "$TMP" && timeout "$RUN_TIMEOUT" "$TMP/pos.elf") >"$TMP/pos.out" 2>/dev/null
  rc=$?
  [ "$rc" -eq 0 ] || fail "positive $name: execution failed (rc=$rc)"
  pos=$((pos + 1))
done
T_POS=$(( $(now_ms) - t0 ))

# ---------------------------------------------------------------- negatives
NEG_FILE="$ROOT/tests/compiler/negative_cases.txt"
[ -s "$NEG_FILE" ] || fail "empty negative corpus"
echo "coldchain: negatives — every one refused with a diagnostic, through S3"
t0=$(now_ms)
neg=0
while IFS= read -r name; do
  [ -n "$name" ] || continue
  out="$TMP/neg.elf"
  rm -f "$out"
  timeout "$COMPILE_TIMEOUT" "$TMP/S3" "$ROOT/tests/compiler/$name.sd" "$out" \
    2>"$TMP/neg.err"
  rc=$?
  if [ "$rc" -eq 0 ] || [ "$rc" -eq 124 ] || [ "$rc" -gt 128 ] ||
     [ -e "$out" ] || ! grep -q 'seedc:' "$TMP/neg.err"; then
    cat "$TMP/neg.err" >&2
    fail "negative $name: not a clean rejection (rc=$rc, artifact=$([ -e "$out" ] && echo yes || echo no))"
  fi
  neg=$((neg + 1))
done < "$NEG_FILE"
T_NEG=$(( $(now_ms) - t0 ))

# ---------------------------------------------------------------- provenance
{
  echo "cold bootstrap provenance — Milestone A (chain runs with no Python)"
  echo "generated: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo "policy: $POLICY"
  echo "python-executed-in-chain: none"
  echo "$CHAIN"
  echo "timings-ms: seed0-build=$T_SEED0_BUILD s1=$T_S1 s2=$T_S2 s3=$T_S3 positives=$T_POS negatives=$T_NEG"
  echo "results: fixed-point S2==S3; positives=$pos; negatives=$neg"
  for u in $("$TMP/seed0" "$ROOT/tools/seed/seed_units.sd" -- \
      "$(dirname "$SEEDC")" "$(basename "$SEEDC")"); do
    echo "sha256 seedc unit $u: $(sha256sum "$(dirname "$SEEDC")/$u" | cut -d' ' -f1)"
  done
  for f in "$ROOT"/bootstrap/*.c "$ROOT"/bootstrap/*.h "$ROOT"/bootstrap/Makefile; do
    echo "sha256 stage0 $(basename "$f"): $(sha256sum "$f" | cut -d' ' -f1)"
  done
  echo "sha256 seed0: $(sha256sum "$TMP/seed0" | cut -d' ' -f1)"
  echo "sha256 S1: $(sha256sum "$TMP/S1" | cut -d' ' -f1)"
  echo "sha256 S2: $(sha256sum "$TMP/S2" | cut -d' ' -f1)"
  echo "sha256 S3: $(sha256sum "$TMP/S3" | cut -d' ' -f1)"
} > "$OUT/provenance.txt" || fail "provenance could not be written"
sed 's/^/  /' "$OUT/provenance.txt"

echo "coldchain: ok — chain (cc -> seed0 -> S1 -> S2 -> S3) in $(( (T_SEED0_BUILD + T_S1 + T_S2 + T_S3) / 1000 )) s; ${pos} positives + ${neg} negatives through the fixed point; provenance: $OUT/provenance.txt"
[ "$OUT" = "$TMP" ] || cp -f "$TMP/seed0" "$TMP/S1" "$TMP/S2" "$TMP/S3" "$OUT/" 2>/dev/null
exit 0
