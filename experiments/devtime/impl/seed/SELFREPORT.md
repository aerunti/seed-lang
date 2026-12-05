# SELFREPORT — logstats (Seed)

## Status

Accepted locally: `BUILD_CLEAN=1 bash build.sh` succeeds, `spec/run_all.sh`
reports **22 passed, 0 failed**, and `spec/perf.sh` reports **PASS** (best
287 ms for 100,000 lines, limit 5 s). The self-test suite
(`tests/run_tests.sh`) passes as well.

## Build attempts

Four build/test cycles against the remote toolchain:

1. Compile error: `set of struct in List requires variable or literal`.
   `set(ref list, i, get(ref other, i))` is rejected for struct elements;
   fixed by binding the element to a `let` first (three call sites).
2. Compile error: `int() only from string in this subset`. `int(byte_at(...))`
   is not allowed; fixed by using the `u8` directly (comparisons with integer
   literals and `u8 - 48` arithmetic work, as seed-libs does).
3. Build OK but 21/22 cases: `20_repeated_flag` expected exit 2 and got 0.
4. Build OK: 22/22 and perf PASS.

## Main difficulties

- **`args()` truncation.** The pinned compiler's `args()` returns at most four
  entries (a limitation also noted in
  `seed-libs/mem/tests/segment_probe.sd`). Case `20_repeated_flag` passes five
  arguments (`--file app.log --top 1 --top 2`), so duplicate-flag detection
  never saw the second `--top`. Worked around by reading the complete
  NUL-separated vector from `/proc/self/cmdline` with `try_read_file`,
  skipping argv[0], and using `args()` only as a fallback.
- **`Map` cap.** The std `Map[string,int]` is limited to 2048 entries and a
  log can have more distinct messages, so aggregation uses sort-by-message and
  run counting instead of a map.
- **No closures/generics.** Merge sort and the comparators are written as
  explicit functions over `List[Entry]` with a `mode` integer.
- **stderr for exit code 2.** Used the documented
  `unsafe { syscall(1, 2, bytes_ptr(b), len(b), ...) }` path followed by
  `exit(2)`.
- **CRLF.** Handled in the line splitter (strip one CR only before an LF; do
  not strip at EOF).

## Left out / limitations

- The argv workaround is Linux-specific; without `/proc/self/cmdline` the
  four-argument cap of `args()` applies.
- Whole-file reading (no streaming); the runtime's read limit bounds file size.
- Error/help text is deliberately simple; only the exit code and the
  `usage:` prefix are contractual.
