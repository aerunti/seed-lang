# logstats (Seed)

Deterministic log statistics tool implemented in Seed for the frozen
`spec/SPEC.md` contract. It is the Seed entry of the development-time bench in
`experiments/devtime`.

## Build

```sh
BUILD_CLEAN=1 bash build.sh   # remove ./logstats and rebuild from source
bash build.sh                 # incremental (skips when the binary is current)
```

`build.sh` uses the repository compiler (`.build/seedc`, produced by
`make toolchain`) and the sibling `../seed-libs` checkout. Override with
`SEEDC` and `SEED_LIBS` if the layout differs. Imports are resolved through
temporary symlinks, so the checkout is not modified.

## Run

```sh
./logstats --file <path> [--level DEBUG|INFO|WARN|ERROR] [--top N]
./logstats -h | --help
```

Exit codes: 0 success/help, 2 usage error, 1 unreadable file. The report has
`total`, `valid`, `malformed`, then one block per printed level (`DEBUG`,
`INFO`, `WARN`, `ERROR`), each message as `<count>\t<message>`, ordered by
count descending and then message in unsigned byte order.

## Decisions

- **No `Map`.** The documented cap is 2048 entries (the 2026-12-05 build
  actually accepted 8192; see `FRICTION.md`), but a log may contain an
  arbitrary number of distinct messages. Each valid line becomes a
  one-count `Entry`; per level the list is merge-sorted by message (grouping
  equal messages), aggregated, then sorted by count/message. Complexity is
  O(n log n) and there is no entry limit.
- **Own line splitter.** `text_lines` keeps `\r`; the implementation splits on
  LF itself and drops a single CR only when it immediately precedes LF. A
  final line without LF still counts.
- **Own argv reader.** This compiler snapshot's `args()` truncates after four
  entries, which cannot represent e.g. `--file X --top 1 --top 2`. On Linux the
  program reads the NUL-separated vector from `/proc/self/cmdline` and falls
  back to `args()` if that read fails.
- Usage errors are written to stderr with `unsafe { syscall(1, 2, ...) }` and
  exit with code 2; unreadable files exit with 1. Messages are free-form (the
  spec does not compare their text).
- Formatting is byte-exact: only `print`/`str` are used, with LF and TAB.

## Limits

- Linux-only argv workaround (`/proc/self/cmdline`); on a system without it the
  four-argument `args()` cap applies.
- A file larger than the runtime's whole-file read limit is not supported
  (`try_read_file` reports an error, exit 1).
- No incremental streaming: the file is read whole.

## Tests

```sh
bash tests/run_tests.sh
```

The script builds if needed and checks aggregation, tie ordering, malformed
lines, empty file, level filtering, `--top` larger than the message count,
CRLF, missing final newline, empty messages, missing file, and usage errors.
