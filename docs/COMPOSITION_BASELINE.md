# Composition baseline

**Status:** M0 template. Fill the reference columns and the workaround
inventory before changing the compiler.
**Base:** `seed-lang` `e2eaca9f`, `seed-libs` `c86933d`.
**Date:** 2026-12-03.

This is the measurement file for the composition track. A feature enters only
if it moves at least one row or removes a workaround listed here.

## 1. Current size

Counted as non-blank, non-comment lines, excluding `build/`, `.build/` and
`.git/`.

| Area | Files | Lines | Code |
|---|---:|---:|---:|
| `lang/compiler` | 24 | 39.102 | 35.105 |
| `lang/examples` | 92 | 2.118 | 1.744 |
| `lang/tests` | 323 | 4.355 | 3.960 |
| `libs` (production) | — | — | 19.172 |
| `libs` (tests) | — | — | 8.584 |
| All `.sd` in both repos | 821 | 83.034 | 72.329 |

Compiler shape:

| Metric | Value |
|---|---:|
| `while` loops | 593 |
| `for` loops | 0 |
| `get(ref ...)` | 1.603 |
| functions | (fill) |

This is the baseline the composition features must move.

## 2. Task corpus

Reference programs must produce identical output. `Seed` is measured from the
current tree; the other columns are the idiomatic reference implementation
(same input/output, no external framework beyond the language's standard
library). Count non-blank/non-comment lines.

| # | Task | Seed | C | Go | Rust | Zig | Notes |
|---|---|---:|---:|---:|---:|---:|---|
| 1 | hello | 3 | | | | | |
| 2 | fizzbuzz | 13 | | | | | |
| 3 | average of a fixed array | 9 | | | | | |
| 4 | UTF-8 vowel count | 14 | | | | | |
| 5 | word count from a file | | | | | | |
| 6 | sort lines by field | 114 | | | | | `sortfield` full CLI |
| 7 | JSON field extraction | | | | | | |
| 8 | HTTP static route | | | | | | |
| 9 | read/count/write with errors | 41 | | | | | `53_count_lines` |
| 10 | `List[Struct]` build/print | | | | | | |
| 11 | generic stack/map use | | | | | | |
| 12 | target-specific module | | | | | | |
| 13 | CLI with 5 commands | | | | | | |
| 14 | parser/scan over bytes | | | | | | |
| 15 | resource wrapper cleanup | | | | | | |

For each row record two numbers:

- **app-only:** lines in the consumer program, with the standard library
  treated as free;
- **delivered:** app + the library lines it needs from this tree.

The second number is the one that shows the ecosystem cost; the first is the one
that shows the language/API ergonomics. Both matter; do not collapse them.

## 3. Package baselines

| Package | Code | Workaround to remove |
|---|---:|---|
| `text` | 352 | duplicated helpers in `cli`/`fs`/`template` |
| `json` | 710 | manual nested access; copied strings |
| `template` | 60 | no loops/partials; no function values |
| `scan` | 77 | manual scanner; views not storable |
| `db` | 148 | blob as hex; flat rows; float text |
| `sortfield` | 114 | 40-line insertion sort; `has`+`get`+`set` counter |
| `http` | 4.810 | app owns routing; no handlers |
| `task` | 152 | library cannot own the spawn loop |
| `io` | 1.303 | `io_macos.sd` copied over `io.sd` |

Fill or correct the package numbers from the current tree; the point is the
before/after delta, not the absolute value.

## 4. Workaround inventory

Every entry names the file/line, the current workaround and the composition
feature that would remove it.

| File | Workaround | Feature |
|---|---|---|
| `libs/db/src/db.sd:10` | blob stored as hex string | C1 `bytes` field |
| `libs/db/src/db.sd:20` | flat rows instead of `List[List[DbValue]]` | C2 nested containers |
| `libs/template/src/template.sd:5` | no loops/partials | C8 function values |
| `libs/task/src/task.sd:8` | caller owns the `spawn` loop | C8 function values |
| `libs/http/src/framework.sd:9` | app owns routing | C8 function values |
| `libs/i18n/src/i18n.sd:3` | no middleware hook | C8 function values |
| `libs/io/src/io_macos.sd:21` | copy `io_macos.sd` over `io.sd` | C7 target imports |
| `libs/scan/src/scan.sd:1` | manual scanner because views cannot be stored | C3/C4 (partial) |
| `libs/sortfield.sd:22` | 40-line insertion sort | C9 `sort_by` |
| `libs/sortfield.sd:70` | `has`+`get`+`set` counter | C3/C10 |
| `lang/compiler/*` | `get(ref nodes, i)` index loops | C3/C4 |
| `lang/compiler/cg_aggregates.sd` | repeated out-params (`em`, `nodes`, `slots`, ...) | refactor, not a language feature |

Add every new workaround found during M0; delete an entry only when the
consumer no longer contains it.

## 5. Baseline measurements

Record on the same host, median of at least three runs:

| Program | Compile ms | Run ms | `mem_live` peak | Binary bytes |
|---|---:|---:|---:|---:|
| hello | | | | |
| fizzbuzz | | | | |
| sortfield 1k lines | | | | |
| count_lines 1 MiB | | | | |
| json 1 MiB | | | | |

These are the numbers a migration must not regress by more than 5% unless the
change is justified and recorded.

## 6. Exit criteria for M0

- Every corpus row has Seed and at least C/Go/Rust/Zig reference numbers.
- The workaround inventory covers the compiler, `libs` and one real consumer
  (`dbmesh` or `sortfield`).
- The baseline numbers are reproducible with the commands in the table.
- The file is committed before the first compiler change.
