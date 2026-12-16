# Testing

Seed has two test layers: **project tests** (run by `seed test`) and the
**package tests** of `seed-libs` (compiled from `run-tests.sd`). Both are
convention-based: a test is a Seed program, and the runner only knows how to
build it, run it, and compare what the contract says.

## Project tests: `seed test`

```sh
seed test                 # project in the current directory
seed test app             # another project
seed test app --filter basic --format tap
seed test --list
```

A project is any directory with `seed.toml`. Tests live under `tests/` in one
of two shapes. `seed new` (and `seed init`) also creates the mandatory project
documents: `AGENTS.md`, `README.md` and `docs/{PRD,SPECS,ROADMAP,CHANGELOG,DECISIONS,RELEASE}.md`.
`AGENTS.md` is the commit/tag contract for agents; `docs/RELEASE.md` is the
pre-tag checklist.

### Simple test: `tests/name.sd`

The runner compiles the file, runs it, and requires **exit status 0**. Stdout
and stderr are not compared (a failure message is shown on error). This is the
original convention and still the smallest way to add a test:

```sd
fn main() {
  if 2 + 2 != 4 {
    print("bad arithmetic");
    exit(1);
  }
}
```

A simple test runs in an empty temporary directory, not in the project. If it
needs fixture files, use a case test.

### Case test: `tests/name/`

A directory containing `test.sd` plus metadata and fixtures. The runner copies
the directory to a temporary working directory, compiles `test.sd`, runs it
with the arguments from `args`, and compares the result.

| File | Required | Meaning |
|---|---|---|
| `test.sd` | yes | the test program |
| `args` | no | one argument per line; an empty file means no arguments |
| `mode` | no | `stdout` (default), `usage`, `ioerr`, `help`, `ok` |
| `expected.stdout` | `stdout`/`ok` | expected stdout, byte for byte |
| `expected.stderr` | no | expected stderr, byte for byte; otherwise only non-empty is required for `usage`/`ioerr` |
| `expected.code` | no | expected exit status (default: 0 for `stdout`/`ok`/`help`, 2 for `usage`, 1 for `ioerr`) |
| other files | no | fixtures copied to the temporary working directory |

Modes:

- `stdout` / `ok`: exit `expected.code`, stdout matches `expected.stdout`,
  stderr empty.
- `usage`: exit 2, stdout empty, stderr non-empty (or exactly
  `expected.stderr`).
- `ioerr`: exit 1, stdout empty, stderr non-empty (or exactly
  `expected.stderr`).
- `help`: exit 0, stderr empty, the first stdout line starts with `usage:`.

Example case:

```
tests/scale/
  test.sd
  args
  expected.stdout
```

`args`:

```
--top
2
```

### Assertions

Inside a test, use the assertion package instead of hand-written checks:

```sd
import "test/src/test.sd";

fn main() {
  assert_eq_int(2 + 2, 4, "sum");
  assert_eq_string("ab" + "c", "abc", "concat");
  print("ok");
}
```

A failed assertion writes `assert failed: <name>: got X, want Y` to stderr and
exits 1, which is exactly what both runners need.

### Runner and output

The same runner is available directly:

```sh
.build/seed_test --project . --seedc .build/seedc
```

- `--filter REGEX` selects tests by name.
- `--list` prints the selected names and exits.
- `--format tap` (default for the tool) emits TAP 13; `--format plain` emits
  the `seed: test ok (...)` lines used by `seed test`.
- `--timeout SECONDS` applies per test (default 120).
- `--keep` keeps the temporary directory for debugging.

The runner itself has a regression test: `make test-runner` creates a temporary
project and checks simple tests, cases, TAP, filtering, the failure path,
symlink refusal and (when `timeout(1)` exists) timeout reporting.

TAP output:

```
TAP version 13
1..2
ok 1 - tests/smoke.sd
not ok 2 - tests/case/
# stdout differs
# ...
# tests 2
# pass 1
# fail 1
```

Exit status: 0 all pass, 1 at least one failed, 2 usage or configuration.

## Package tests: `seed-libs`

`seed-libs` has one test per package:

```
<pkg>/tests/<pkg>_test.sd
```

The package test must print **exactly** `ok` on stdout and exit 0. The runner
is `run-tests.sd` (POSIX, a compiled Seed tool) / `run-tests-windows.sd`
(Windows, compiled with the native compiler), driven by `tests/units.txt`.

To discover packages instead of using the explicit list:

```sh
SEED_UNITS_DISCOVER=1 ./run-tests
```

Discovery finds every `<pkg>/tests/<pkg>_test.sd`. The explicit list stays the
default because the macOS arm64 gate appends and overlays packages.

The `test` package works here too; a package test can be:

```sd
import "../src/test.sd";

fn main() {
  assert_eq_int(1 + 1, 2, "sum");
  print("ok");
}
```

## Platform note

The case-test format, `--filter`, `--format`, `--list` and the TAP output are
implemented in the POSIX toolchain (`tools/seed/seed_test.sd`). The PowerShell
`seed test` still runs `tests/*.sd` with exit-status checking only; porting the
case runner is a separate task.

## Rules of thumb

- One behaviour per test; name it after the behaviour, not the function.
- Keep tests deterministic: no network, no wall-clock dependence, no ordering
  assumption between tests (the runner executes them sequentially).
- Fixtures belong in the case directory; do not write into the checkout.
- Prefer assertions over printing and comparing by eye; a test that cannot
  fail is not a test.
