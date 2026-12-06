#!/usr/bin/env bash
# macos_arm64_corpus.sh - fast M2/M3 slice of the shared native corpus.
#
# This gate used to carry its own compile/run/golden loop, duplicating
# tools/seed/seed_native.sd.  The loop, the goldens and the ad-hoc signing now
# live in that runner; this file only names the 42 examples that make up the
# quick arm64 slice and selects the macos-arm64 target.  The complete 293-case
# corpus remains `make gates-fast-macos`.
#
# The slice is a selection, not a second suite: every name here is a repository
# example with its reviewed `.out` golden, compiled to a signed Mach-O and run
# natively by the same code the Linux gate uses.
set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT" || exit 1

if [ "$(uname -s)" != "Darwin" ] || [ "$(uname -m)" != "arm64" ]; then
  echo "macos-arm64-corpus: skipped (requires macOS arm64)"
  exit 0
fi
command -v codesign >/dev/null 2>&1 || { echo "macos-arm64-corpus: codesign required" >&2; exit 1; }

# M2 core plus the portable M3 file/error/task slice. Network has its own
# loopback gate while the rest of the socket surface lands.
export SEED_TEST_TARGET=macos-arm64
export SEED_TEST_SUBSET="01_hello 05_file_io 20_lines 49_try_read_file 02_fib 03_structs 08_arrays 09_strings 14_control 30_containers 33_ptr 19_widths 76_f64_abi 77_f64_format 24_parallel_for 25_spawn 26_spawn_buffer 27_join_implicit 28_par_matrix 35_task_lexical_scope 79_parallel_reduce 16_const 21_fizzbuzz 23_swap 36_assignment_order_array 36_storage_widths 44_container_params 47_enum_copy 54_average 68_for_list 69_for_list_field 71_match_ref 72_for_map 73_string_order 74_long_chain 78_view 80_stored_result 81_string_slice_copies 85_shared_file_handles rune_arith result_file_bind try_open_bind"

APP="$ROOT/.build/seed_native"
[ -x "$ROOT/.build/seedc" ] || { echo "macos-arm64-corpus: .build/seedc is required" >&2; exit 1; }
if [ ! -x "$APP" ]; then
  "$ROOT/.build/seedc" "$ROOT/tools/seed/seed_native.sd" "$APP" macos-arm64 || exit 1
  chmod +x "$APP"
  codesign --force --sign - "$APP" >/dev/null 2>&1 || true
fi
SEED_ROOT="$ROOT" SEEDC="$ROOT/.build/seedc" "$APP"
rc=$?
if [ "$rc" -eq 0 ]; then
  echo "macos-arm64-corpus: ok ($(wc -w <<< "$SEED_TEST_SUBSET") examples through the shared runner)"
fi
exit "$rc"
