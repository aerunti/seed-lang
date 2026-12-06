#!/usr/bin/env bash
# N9 P6 — native test runner: the subset-legal cases of `make test`, gated
# with no Python anywhere. The compiler is produced by the cold chain
# (cc -> seed0 -> S1, the same chain Milestone A gates) and used for
# --check and compilation; positives run as ELFs against the reviewed
# goldens that already guard `make test`.
#
# Scope: cases the announced subset (docs/DEVELOPMENT.md) covers; every
# in-subset positive now passes natively (the last defects, native print of
# bytes and bytes(str)/str(bytes), were fixed in the emitter).
# Out-of-subset negatives
# (move/file/spawn/unsafe/enum/match/ptr/try/parallel) test rules the
# native checker does not have yet; the native negative corpus stays the
# 93 compiler-corpus negatives (checkgate.sh) plus the in-subset cases below, whose
# expectations in tests/negative_native/ name the same rule in the
# checker's documented phrasing.
set -u
set -o pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# SEED_TEST_TARGET=macos-arm64 or macos-x86-64 builds every case as a native
# Mach-O instead of an ELF. The case lists, goldens and checks are the same;
# the arm64 writer needs an external ad-hoc signature, the x86-64 writer signs
# in-process, so the x86-64 path deliberately runs the writer's own signature.
TARGET="${SEED_TEST_TARGET:-native}"
MACOS=0
MACOS_X64=0
if [ "$TARGET" = "macos-arm64" ] || [ "$TARGET" = "macos-x86-64" ]; then
  MACOS=1
fi
if [ "$TARGET" = "macos-x86-64" ]; then MACOS_X64=1; fi
# Cases the x86-64 target refuses by design. Empty today: parallel for and
# bytes tasks both landed; the list stays so a future gap is named, not hidden.
X64_SKIP=""
x64_skip_has() {
  case " $X64_SKIP " in *" $1 "*) return 0 ;; esac
  return 1
}
x64_skip_reason() {
  case "$1" in
    *) echo "parallel for" ;;
  esac
}
SUBSET="${SEED_TEST_SUBSET:-}"
CC="${CC:-cc}"
STAGE0_CFLAGS="${STAGE0_CFLAGS:--std=c11 -O2 -Wall -Wextra}"
COMPILE_TIMEOUT="${SEED_TEST_COMPILE_TIMEOUT:-120}"
SELF_TIMEOUT="${SEED_TEST_SELF_TIMEOUT:-600}"
CASE_TIMEOUT="${SEED_TEST_CASE_TIMEOUT:-30}"
# macOS has no `timeout(1)`. Homebrew coreutils installs it as gtimeout, which
# is not on a non-interactive PATH; probe the standard prefixes. If neither
# exists, run the command unbounded instead of failing every case.
TIMEOUT_BIN=""
for cand in timeout gtimeout /opt/homebrew/bin/gtimeout /usr/local/bin/gtimeout; do
  found="$(command -v "$cand" 2>/dev/null || true)"
  if [ -n "$found" ]; then TIMEOUT_BIN="$found"; break; fi
  if [ -x "$cand" ]; then TIMEOUT_BIN="$cand"; break; fi
done
timeout() {
  secs="$1"
  shift
  if [ -n "$TIMEOUT_BIN" ]; then
    "$TIMEOUT_BIN" "$secs" "$@"
  else
    "$@"
  fi
}
if ! TMP="$(mktemp -d)"; then
  echo "test-native: failed to create temporary directory" >&2
  exit 1
fi
trap 'rm -rf "$TMP"' EXIT

SEEDC_SOURCE="$ROOT/compiler/seedc.sd"
pass=0
fail=0
skip=0

fail_case() {
  echo "FAIL $1"
  shift
  for line in "$@"; do echo "  $line"; done
  fail=$((fail + 1))
}

# The full gate runs the cold chain once via COLD_CHAIN_ONLY; the broad/fast
# tiers reuse the compiler built by the toolchain target.
COLD_CHAIN_ONLY="${COLD_CHAIN_ONLY:-0}"
if [ "$MACOS" = "1" ] && [ "$COLD_CHAIN_ONLY" != "1" ]; then
  if ! make -C "$ROOT/bootstrap" seed0 >"$TMP/seed0-build.log" 2>&1; then
    echo "test-native: FAIL — stage-0 build failed:"
    sed 's/^/  /' "$TMP/seed0-build.log"
    exit 1
  fi
  cp "$ROOT/bootstrap/seed0" "$TMP/seed0"
  chmod +x "$TMP/seed0"
  NAT="$TMP/seed0"
  echo "test-native: $TARGET target via seed0"
elif [ "$COLD_CHAIN_ONLY" != "1" ] && [ -n "${SEEDC:-}" ] && [ -x "${SEEDC}" ]; then
  NAT="$SEEDC"
  if [ -n "${SEED0:-}" ] && [ -x "${SEED0}" ]; then
    cp "$SEED0" "$TMP/seed0"
    chmod +x "$TMP/seed0"
  else
    if ! "$CC" $STAGE0_CFLAGS -I "$ROOT/bootstrap" "$ROOT"/bootstrap/*.c \
         -o "$TMP/seed0" 2>"$TMP/stage0.err"; then
      echo "test-native: FAIL — stage-0 build failed:"
      sed 's/^/  /' "$TMP/stage0.err"
      exit 1
    fi
  fi
  echo "test-native: using prebuilt compiler $SEEDC"
else
  # cold chain to the compiler: cc -> seed0 -> S1 (S1 validates itself with
  # the fixed point proved by the chain gate; here it is the tool, not the
  # subject — the subject is the corpus).
  if ! "$CC" $STAGE0_CFLAGS -I "$ROOT/bootstrap" "$ROOT"/bootstrap/*.c \
       -o "$TMP/seed0" 2>"$TMP/stage0.err"; then
    echo "test-native: FAIL — stage-0 build failed:"
    sed 's/^/  /' "$TMP/stage0.err"
    exit 1
  fi
  if ! (cd "$ROOT" && timeout "$SELF_TIMEOUT" "$TMP/seed0" "$SEEDC_SOURCE" -- "$SEEDC_SOURCE" "$TMP/S1" \
        2>"$TMP/self.err"); then
    echo "test-native: FAIL — seedc did not compile under seed0:"
    sed 's/^/  /' "$TMP/self.err"
    exit 1
  fi
  chmod +x "$TMP/S1"
  NAT="$TMP/S1"
  echo "test-native: compiler from the cold chain (cc -> seed0 -> S1), no Python"
fi
compile_case() { # src out errfile
  if [ "$MACOS" = "1" ]; then
    if ! timeout "$COMPILE_TIMEOUT" "$NAT" "$SEEDC_SOURCE" -- "$1" "$2" "$TARGET" 2>"$3"; then
      return 1
    fi
    if [ "$MACOS_X64" = "1" ]; then
      # The x86-64 writer emits its own ad-hoc signature.
      return 0
    fi
    if command -v codesign >/dev/null 2>&1; then
      codesign --force --sign - "$2" >/dev/null 2>&1 || return 1
    else
      return 1
    fi
    return 0
  fi
  timeout "$COMPILE_TIMEOUT" "$NAT" "$1" "$2" 2>"$3"
}

check_case() { # src errfile
  if [ "$MACOS" = "1" ]; then
    timeout "$CASE_TIMEOUT" "$NAT" "$SEEDC_SOURCE" -- --check "$1" >/dev/null 2>"$2"
  else
    timeout "$CASE_TIMEOUT" "$NAT" --check "$1" >/dev/null 2>"$2"
  fi
}

if [ "$COLD_CHAIN_ONLY" = "1" ]; then
  echo "test-native: cold chain build and self-check ok"
  exit 0
fi

POSITIVES="01_hello 02_fib 03_structs 14_control 16_const 21_fizzbuzz 23_swap 34_lexical_scope 35_assignment_order rune_arith 10_ref 09_strings 25_spawn 26_spawn_buffer 27_join_implicit 35_task_lexical_scope 07_import 40_loop_break_resource 41_return_drops 42_result_file 43_try_open 44_container_params 45_try_close 46_io_pair 47_enum_copy 48_list_return 49_try_read_file 50_result_list 51_resource_file 52_resource_move 53_count_lines 54_average 55_vowels 56_result_param 57_result_annotated 58_resource_close 59_resource_nested 60_result_resource 61_try_out 62_try_list 63_try_resource 64_ref_bytes 65_alloc_baseline 66_field_borrow 67_ref_field_borrow 04_memory_scope 05_file_io 08_arrays 11_file_move 12_leak 13_copy 15_return_scope 17_file_scope 18_kernel_ring 19_widths 20_lines 22_loop_cleanup 24_parallel_for 28_par_matrix 29_utf8 30_containers 31_enums 32_result_option 33_ptr 34_ptr_index_once 36_assignment_order_array 36_storage_widths 37_match_resource_branches 38_resource_terminated_branches 39_short_circuit_resource 71_match_ref 72_for_map 73_string_order 74_long_chain 76_f64_abi 77_f64_format 78_view 79_parallel_reduce 80_stored_result 81_string_slice_copies 82_clock_monotonic 83_ghash_window 90_adoption 91_csv 92_json result_file_bind try_open_bind"
run_positive() { # name
  local name="$1"
  if [ "$MACOS_X64" = "1" ] && x64_skip_has "$name"; then
    echo "SKIP $name ($(x64_skip_reason "$name"); see PORT_MACOS_ARM64.md)"
    skip=$((skip + 1))
    return
  fi
  src="$ROOT/examples/$name.sd"
  golden="$ROOT/examples/$name.out"
  wd="$TMP/pos-$name"; mkdir -p "$wd"
  if ! compile_case "$src" "$wd/prog.elf" "$wd/compile.err"; then
    fail_case "$name (compile)" "$(cat "$wd/compile.err")"
    return
  fi
  chmod +x "$wd/prog.elf"
  if ! (cd "$wd" && timeout "$CASE_TIMEOUT" ./prog.elf >"$wd/stdout.txt" 2>"$wd/stderr.txt"); then
    fail_case "$name (run)" "$(cat "$wd/stderr.txt")"
    return
  fi
  if ! cmp -s "$golden" "$wd/stdout.txt"; then
    fail_case "$name (golden)" "expected:" "$(cat "$golden")" "got:" "$(cat "$wd/stdout.txt")"
    return
  fi
  pass=$((pass + 1))
}

if [ -n "$SUBSET" ]; then
  # Subset mode: run exactly the named examples and skip the negative,
  # runtime-failure, UTF-8 and exit-status sections. Used by the fast
  # target-specific corpus gates, which share this runner.
  for name in $SUBSET; do run_positive "$name"; done
  echo
  echo "test-native: subset pass=$pass fail=$fail"
  [ "$fail" -eq 0 ] || { echo "test-native: FAIL"; exit 1; }
  exit 0
fi
for name in $POSITIVES; do run_positive "$name"; done

for spec in 'resource_list:9|22|9|22|2|11|33|11|33|0|true|failed|true|1|1|1|true|1|true' 'struct_field_order:1|2|4|3|1|2|4|3|1|2|4|3' 'try_composition:true|number error|91|dynamic 123|indexed 23|resource error|9|true' 'try_file_resource:2|true|failed as expected|true|local failed as expected|true|5|6|true|pair failed as expected|true|local pair failed as expected|true|open failed as expected|true|move failed as expected|true|1|1|73|true|argument failure|true|1|71|true|1|true|argument failure|true|1|72|true|argument failure|true|1|74|true|1|75|true|reverse failed as expected|true|1|76|true' 'list_index:1|2|9|1|2|5|7|2|new|dynamic 17|dynamic 17|true|true|true|true|true|true|false|44|1|index failure|index failure|true' 'struct_literal_arg:1|2|7|8|1|2|4|3|8|failure|failure|failure|failure|failure|2|true|failure|true'; do
  name="${spec%%:*}"
  expected="${spec#*:}"
  wd="$TMP/pos-$name"; mkdir -p "$wd"
  if compile_case "$ROOT/tests/windows/$name.sd" "$wd/prog.elf" "$wd/compile.err"; then
    chmod +x "$wd/prog.elf"
    if (cd "$wd" && timeout "$CASE_TIMEOUT" ./prog.elf >"$wd/stdout.txt" 2>"$wd/stderr.txt") &&
       [ "$(tr '\n' '|' <"$wd/stdout.txt" | sed 's/|$//')" = "$expected" ]; then
      pass=$((pass + 1))
    else
      fail_case "$name (run)" "$(cat "$wd/stderr.txt")" "$(cat "$wd/stdout.txt")"
    fi
  else
    fail_case "$name (compile)" "$(cat "$wd/compile.err")"
  fi
done

# Checked unaligned 64-bit byte accesses and store no-mutation behavior.
wd="$TMP/pos-byte64"; mkdir -p "$wd"
if compile_case "$ROOT/tests/byte64.sd" "$wd/prog.elf" "$wd/compile.err"; then
  chmod +x "$wd/prog.elf"
  if (cd "$wd" && timeout "$CASE_TIMEOUT" ./prog.elf >"$wd/stdout.txt" 2>"$wd/stderr.txt") &&
     [ "$(cat "$wd/stdout.txt")" = "byte64 ok" ]; then
    pass=$((pass + 1))
  else
    fail_case "byte64 (run)" "$(cat "$wd/stderr.txt")"
  fi
else
  fail_case "byte64 (compile)" "$(cat "$wd/compile.err")"
fi

NAT_NEGATIVES="for_over_view view_stored view_returned view_to_value_param append_bytes_bytes variant_as_function match_pattern_needs_enum f64_struct_field disk_on_host structlit_field_base structlit_arg struct_nested_resource_moved structlit_arg_wrong_type list_index_arg_wrong_type bytes_concat str_f64 array_string_element for_list_field_not_list rune_constant_range undefined const_assign ref_alias ref_temp string_immutable list_wrong_element string_index mixed_numeric float_mod literal_range missing_return_branch missing_return_loop void_returns_value nonvoid_return_no_value try_wrong_return try_enum_mismatch try_option_mismatch array_resource_local array_struct_local array_file_local result_param_unconsumed result_param_branch result_ann_wrong_payload close_plain_struct resource_close_twice resource_use_after_close resource_nested_not_literal resource_nested_wrong_type result_resource_bind result_resource_payload_var file_field_bad_init file_field_dup file_field_move close_field file_field_assign file_field_let file_field_return struct_field_assign syscall_outside_unsafe syscall_arity syscall_arg_type syscall_ref_arg bytes_ptr_temp ref_buf_return ref_map_return ref_buf_local ref_buf_assign ref_map_assign ref_list_local ref_list_field field_borrow_buf field_borrow_not_list byte_index_string_bad byte_index_range_bad array_index_string_bad array_u8_range_bad array_index_too_many_bad bytes_index_not_int_bad bytes_index_set_not_int_bad array_index_not_int_bad list_index_syntax_bad list_index_wrong_value list_index_u8_range list_push_resource_native list_set_resource_native list_push_u8_range list_set_u8_range list_push_float_into_int list_set_float_into_int list_index_nested_field list_resource_index slice_bounds_not_int_bad len_int_bad byte_at_type_bad byte_at_index_bad len_arity_bad push_arity_bad str_arity_bad use_after_move use_after_move_param use_after_close double_close print_resource ref_escape ref_resource_move ref_copy_alias array_resource_duplicate array_resource_moved branch_move loop_second_move while_second_move while_condition_second_move match_branch_moved short_circuit_maybe_moved branch_intra_use_bad result_ignored  result_file_default result_file_moved result_file_discard result_file_assign result_file_ref result_file_type try_open_type try_open_arity  try_close_expr try_close_twice try_close_type list_return_bad try_read_file_type result_list_bind resource_use_after_move resource_assign resource_param resource_return resource_list resource_list_borrow_alias resource_list_moved resource_list_get push_moved_resource resource_discard join_twice match_non_exhaustive match_resource_enum move_field neg_ptr_unsafe par_break par_cross_read par_exit_direct par_global_call par_index_alias par_iterable par_mutate_outer_buf par_mutate_outer_list par_ptr_index par_ptr_index_indirect par_read_before_write par_recursive_file_effect par_recursive_unsafe_effect par_return par_shadow_index par_shadow_outer_loop par_shared_write par_spawn_file_effect par_spawn_unsafe par_transit_exit par_transitive_file_effect par_transposed par_unsafe par_unsafe_direct par_unsafe_function par_unsafe_indirect par_write_file par_write_outer_file ptr_index_unsupported ptr_index_without_unsafe ptr_outside_with_flag recursive_struct ref_nested_alias spawn_global spawn_global_indirect spawn_moved_resource spawn_ref_param task_copy task_escape try_on_int type_mismatch unknown_variant unsafe_fn_call_without_block unsafe_outside generic_wrong_arity generic_unknown_type generic_duplicate_param generic_main generic_struct_wrong_arity generic_enum_unknown_type generic_struct_duplicate_param generic_resource_wrong_arity generic_infer_variable generic_infer_conflict generic_infer_missing generic_infer_enum_none function_value_wrong_sig function_value_no_annotation function_value_as_int closure_capture_type closure_reassign closure_escape closure_param_type closure_ret_type closure_nested main_result map_index_key_type list_ref_index_type list_ref_index_conflict index_field_string index_field_unknown for_list_owning_struct for_map_pair_list nested_list_set_type nested_list_copy nested_list_owning nested_list_use_after_move bytes_field_copy bytes_field_assign import_target_missing ns_private ns_unknown ns_noncall ns_dup_alias for_mutate_list for_mutate_map for_mutate_index pub_bad loop_move_no_rebind map_list_return"
for name in $NAT_NEGATIVES; do
  src="$ROOT/tests/negative/$name.sd"
  expected="$ROOT/tests/negative_native/$name.err"
  if [ ! -f "$expected" ]; then
    fail_case "$name (expected)" "missing $expected"
    continue
  fi
  wd="$TMP/neg-$name"; mkdir -p "$wd"
  rc=0
  check_case "$src" "$wd/stderr.txt" || rc=$?
  if [ "$rc" -eq 124 ]; then
    fail_case "$name" "time limit exceeded"
    continue
  fi
  if [ "$rc" -gt 128 ]; then
    fail_case "$name" "crash (rc=$rc), not a rejection"
    continue
  fi
  if [ "$rc" -eq 0 ]; then
    fail_case "$name" "expected refusal, but the checker accepted it"
    continue
  fi
  got_msg=$(sed -E 's/line [0-9]+, column [0-9]+: //; s/line [0-9]+: //' "$wd/stderr.txt")
  want_msg=$(sed -E 's/line [0-9]+, column [0-9]+: //; s/line [0-9]+: //' "$expected")
  if ! printf '%s\n' "$got_msg" | grep -F -q "$want_msg"; then
    fail_case "$name (diagnostic)" "expected substring: $(cat "$expected")" "got: $(cat "$wd/stderr.txt")"
    continue
  fi
  pass=$((pass + 1))
done

# Defined runtime failures (DECISIONS §4: a failure in safe code is a defined
# runtime error, never a fault). Each program must compile, run, and die with
# exit status 1 and that message. A regression to SIGSEGV/SIGFPE (139/136) or to
# exit 0 fails the gate.
RUNTIME_FAILS="
str_bytes_utf8|$ROOT/tests/known_gaps/str_bytes_utf8.sd|seedc: invalid UTF-8 in bytes
division_zero|$ROOT/tests/negative/division_zero.sd|seedc: division by zero
slice_oob|$ROOT/tests/negative/slice_oob.sd|seedc: index out of bounds in List
list_get_bounds|$ROOT/tests/negative/list_get_bounds.sd|seedc: index out of bounds in List
resource_list_oob|$ROOT/tests/windows/resource_list_oob.sd|seedc: index out of bounds in List
map_missing_key|$ROOT/tests/negative/map_missing_key.sd|seedc: missing key in Map
map_overflow|$ROOT/tests/negative/map_overflow.sd|seedc: Map overflow
bounds|$ROOT/tests/negative/bounds.sd|seedc: array index out of bounds
buffer_negative|$ROOT/tests/negative/buffer_negative.sd|seedc: out of memory or invalid size
list_index|$ROOT/tests/compiler/list_index.sd|seedc: index out of bounds in List
list_pop_empty|$ROOT/tests/compiler/list_pop_empty.sd|seedc: pop from empty List
map_missing|$ROOT/tests/compiler/map_missing.sd|seedc: missing key in Map
conv_bad|$ROOT/tests/compiler/conv_bad.sd|seedc: int() from invalid string
int_empty|$ROOT/tests/negative/int_empty.sd|seedc: int() from invalid string
gate_failure|$ROOT/tests/compiler/gate_failure.sd|intentional failure
stack_overflow|$ROOT/tests/negative/stack_overflow.sd|seedc: stack overflow
die_message|$ROOT/tests/negative/die_message.sd|boom
shift_count_range|$ROOT/tests/negative/shift_count_range.sd|seedc: shift count out of range
rune_range|$ROOT/tests/negative/rune_range.sd|seedc: rune out of range
slice_rune_boundary|$ROOT/tests/negative/slice_rune_boundary.sd|seedc: string slice cuts a character
"
while IFS='|' read -r rname rsrc rwant; do
  [ -n "$rname" ] || continue
  wd="$TMP/rt-$rname"; mkdir -p "$wd"
  if ! compile_case "$rsrc" "$wd/prog.elf" "$wd/compile.err"; then
    fail_case "$rname (compile)" "$(cat "$wd/compile.err")"
    continue
  fi
  chmod +x "$wd/prog.elf"
  rc=0
  (cd "$wd" && timeout "$CASE_TIMEOUT" ./prog.elf >"$wd/stdout.txt" 2>"$wd/stderr.txt") || rc=$?
  if [ "$rc" -eq 124 ]; then
    fail_case "$rname" "time limit exceeded"
    continue
  fi
  if [ "$rc" -eq 0 ]; then
    fail_case "$rname" "expected a defined runtime failure, got exit 0"
    continue
  fi
  if [ "$rc" -ne 1 ]; then
    fail_case "$rname" "exit $rc, not a defined error (a fault is not a failure message)"
    continue
  fi
  if ! grep -F -q "$rwant" "$wd/stderr.txt"; then
    fail_case "$rname (message)" "expected: $rwant" "got: $(cat "$wd/stderr.txt")"
    continue
  fi
  pass=$((pass + 1))
done <<EOF
$RUNTIME_FAILS
EOF

# UTF-8 boundary cases for str(bytes). Each case runs separately because an
# invalid sequence terminates the process.
while IFS='|' read -r expected bytes; do
  [ -n "$expected" ] || continue
  src="$TMP/utf8.sd"
  printf 'fn main() { let b = buffer(%s); ' "$(wc -w <<< "$bytes")" > "$src"
  i=0
  for byte in $bytes; do
    printf 'b[%s] = %s; ' "$i" "$byte" >> "$src"
    i=$((i + 1))
  done
  cp "$src" "$TMP/utf8-stage0.sd"
  printf 'let s = str(b); }\n' >> "$TMP/utf8-stage0.sd"
  stage0_rc=0
  "$TMP/seed0" "$TMP/utf8-stage0.sd" >"$TMP/utf8-stage0.out" 2>"$TMP/utf8-stage0.err" || stage0_rc=$?
  if { [ "$expected" = valid ] && [ "$stage0_rc" -ne 0 ]; } ||
     { [ "$expected" = invalid ] && { [ "$stage0_rc" -eq 0 ] || ! grep -q 'invalid UTF-8' "$TMP/utf8-stage0.err"; }; }; then
    fail_case "stage0 utf8 $bytes" "exit $stage0_rc: $(cat "$TMP/utf8-stage0.err")"
  fi
  printf 'let s = str(b); print(len(s)); }\n' >> "$src"
  if ! compile_case "$src" "$TMP/utf8.elf" "$TMP/utf8-compile.err"; then
    fail_case "utf8 $bytes" "$(cat "$TMP/utf8-compile.err")"
    continue
  fi
  chmod +x "$TMP/utf8.elf"
  rc=0
  "$TMP/utf8.elf" >"$TMP/utf8.out" 2>"$TMP/utf8.err" || rc=$?
  if [ "$expected" = valid ] && [ "$rc" -eq 0 ] && [ "$(cat "$TMP/utf8.out")" = "$i" ]; then
    pass=$((pass + 1))
  elif [ "$expected" = invalid ] && [ "$rc" -eq 1 ] && grep -q 'invalid UTF-8' "$TMP/utf8.err"; then
    pass=$((pass + 1))
  else
    fail_case "utf8 $bytes" "exit $rc: $(cat "$TMP/utf8.err")"
  fi
done <<'EOF'
valid|
valid|0 65 127
valid|194 128
valid|224 160 128
valid|237 159 191
valid|240 144 128 128
valid|244 143 191 191
invalid|128
invalid|192 128
invalid|226 130
invalid|224 159 191
invalid|237 160 128
invalid|240 143 191 191
invalid|244 144 128 128
invalid|245 128 128 128
invalid|194 65
EOF

# Exit-status cases: the program must print the golden and exit with that code.
# exit(code) is a builtin (LANGUAGE 7.1); this pins both the status and that the
# code after it does not run.
EXIT_STATUS="
70_exit|7
"
while IFS='|' read -r xname xcode; do
  [ -n "$xname" ] || continue
  src="$ROOT/examples/$xname.sd"
  golden="$ROOT/examples/$xname.out"
  wd="$TMP/exit-$xname"; mkdir -p "$wd"
  if ! compile_case "$src" "$wd/prog.elf" "$wd/compile.err"; then
    fail_case "$xname (exit compile)" "$(cat "$wd/compile.err")"
    continue
  fi
  chmod +x "$wd/prog.elf"
  rc=0
  (cd "$wd" && timeout "$CASE_TIMEOUT" ./prog.elf) >"$wd/stdout.txt" 2>"$wd/stderr.txt" || rc=$?
  if [ "$rc" -ne "$xcode" ]; then
    fail_case "$xname (exit status)" "expected $xcode, got $rc"
    continue
  fi
  if ! cmp -s "$golden" "$wd/stdout.txt"; then
    fail_case "$xname (exit golden)" "expected:" "$(cat "$golden")" "got:" "$(cat "$wd/stdout.txt")"
    continue
  fi
  pass=$((pass + 1))
done <<EOF
$EXIT_STATUS
EOF

echo
echo "test-native: pass=$pass fail=$fail skip=$skip"
if [ "$fail" -ne 0 ]; then
  echo "test-native: FAIL"
  exit 1
fi
echo "test-native: ok ($(wc -w <<< "$POSITIVES") positives vs goldens, $(wc -w <<< "$NAT_NEGATIVES") native refusals, $(printf '%s' "$RUNTIME_FAILS" | grep -c .) defined runtime failures, $skip known gaps, no Python)"
