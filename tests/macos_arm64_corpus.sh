#!/usr/bin/env bash
# macos_arm64_corpus.sh - native arm64 behaviour gate (M2/M3 slice).
#
# Compiles the recorded language examples with the compiler-owned Mach-O
# backend, signs them ad hoc, runs them natively and compares stdout with the
# repository goldens.  It is independent of the Linux x86-64 gates.
set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT" || exit 1

if [ "$(uname -s)" != "Darwin" ] || [ "$(uname -m)" != "arm64" ]; then
  echo "macos-arm64-corpus: skipped (requires macOS arm64)"
  exit 0
fi
command -v codesign >/dev/null 2>&1 || { echo "macos-arm64-corpus: codesign required" >&2; exit 1; }

TMP=$(mktemp -d "${TMPDIR:-/tmp}/seed-arm64-corpus.XXXXXX") || exit 1
trap 'rm -rf "$TMP"' EXIT

if ! make -C bootstrap seed0 >"$TMP/bootstrap.log" 2>&1; then
  echo "macos-arm64-corpus: bootstrap failed" >&2
  sed 's/^/  /' "$TMP/bootstrap.log" >&2
  exit 1
fi
SEED0="$ROOT/bootstrap/seed0"

# M2 core and the portable M3 file/error/task slice.  Network has its own
# loopback gate while the rest of the socket surface lands.
CASES="01_hello 05_file_io 20_lines 49_try_read_file 02_fib 03_structs 08_arrays 09_strings 14_control 30_containers 33_ptr 19_widths 76_f64_abi 77_f64_format 24_parallel_for 25_spawn 26_spawn_buffer 27_join_implicit 28_par_matrix 35_task_lexical_scope 79_parallel_reduce 16_const 21_fizzbuzz 23_swap 36_assignment_order_array 36_storage_widths 44_container_params 47_enum_copy 54_average 68_for_list 69_for_list_field 71_match_ref 72_for_map 73_string_order 74_long_chain 78_view 80_stored_result 81_string_slice_copies 85_shared_file_handles rune_arith result_file_bind try_open_bind"

pass=0; fail=0
for name in $CASES; do
  src="examples/$name.sd"
  exp="examples/$name.out"
  [ -f "$src" ] || continue
  out="$TMP/$name"
  log="$TMP/$name.log"
  if ! "$SEED0" compiler/seedc.sd -- "$src" "$out" macos-arm64 >"$log" 2>&1; then
    echo "FAIL $name: compile"
    sed 's/^/  /' "$log" | head -5
    fail=$((fail+1)); continue
  fi
  chmod +x "$out" || { echo "FAIL $name: chmod"; fail=$((fail+1)); continue; }
  if ! codesign --force --sign - "$out" >/dev/null 2>&1; then
    echo "FAIL $name: codesign"; fail=$((fail+1)); continue
  fi
  perl -e 'alarm 10; exec @ARGV' "$out" >"$TMP/$name.actual" 2>"$TMP/$name.err"
  rc=$?
  if [ "$name" = "70_exit" ]; then
    [ "$rc" -eq 7 ] || { echo "FAIL $name: exit $rc"; fail=$((fail+1)); continue; }
  elif [ "$rc" -ne 0 ]; then
    echo "FAIL $name: run rc=$rc $(head -c 80 "$TMP/$name.err")"
    fail=$((fail+1)); continue
  fi
  if ! cmp -s "$exp" "$TMP/$name.actual"; then
    echo "FAIL $name: output differs"
    diff <(head -20 "$exp") <(head -20 "$TMP/$name.actual") | head -8
    fail=$((fail+1)); continue
  fi
  pass=$((pass+1))
done

echo "macos-arm64-corpus: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
