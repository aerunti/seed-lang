# Comparative benchmarks

Same problems, several implementations, one measured answer per row.

Method and accepted records: [`docs/BENCHMARKS.md`](../../docs/BENCHMARKS.md)
(protocol, limits, findings and the generated tables). This file is only the
map of the directory.

| path | what it is |
| --- | --- |
| `corpus/<workload>/c/` | the C source, the control |
| `corpus/<workload>/rust/` | the Rust source |
| `corpus/<workload>/go/` | the Go source (added 2026-11-15, a GC runtime column) |
| `corpus/<workload>/zig/` | the Zig source (added 2026-11-15, ReleaseFast: the closest peer) |
| `corpus/<workload>/seed/` | the seed-core source, used by both seed-core rows |
| `input.sh` | deterministic text inputs for the core workloads |
| `variants/<workload>/` | programs with the corpus's answer, spelled so an optimiser has nothing left to do |
| `reference.sh` | the oracle: computes the expected output for any `n`, self-tests against published values |
| `runner.c` | launcher that measures one child (wall, peak RSS, CPU, exit) so the harness never measures itself |
| `measure.sh` | builds, verifies, warms up, samples; writes `scratch/results.json` |
| `report.sh` | renders tables, evaluates the gate, writes the marker region in the doc |
| `controls.sh` | negative controls: broken evidence must make `--strict` fail |
| `codegen.sh` | the codegen gate over `variants/`: bytes and timings of one compiler against itself |
| `run.sh` | the whole thing in the right order |
| `scratch/` | binaries, toolchain caches, results: gitignored, disposable |

```
bash experiments/comparative/run.sh              # core baseline
bash experiments/comparative/run.sh --strict     # core gate
bash experiments/comparative/run.sh --quick      # reduced sizes, ~20 s
bash experiments/comparative/run.sh --tier micro # historical mechanism suite
make bench-compare bench-compare-strict          # same, through the Makefile
make bench-codegen                               # the variants gate
bash experiments/comparative/reference.sh --selftest   # the oracle, no toolchains
```

## Where the toolchains come from

`cc`, `rustc`, `go` and `zig` are looked up (or given by `CC`, `RUSTC`, `GO`,
`ZIG`), and each is identified by the sha256 of the binary that actually runs.
A missing one is a SKIP row, refused by `--strict`; Go's module caches and Zig's
cache live under `scratch/`, so a measurement writes nothing to `$HOME`. The native
`seedc` is the exception: `measure.sh` **builds** it through
`tools/seed/seedbuild.sd`, whose cache key hashes `compiler/seedc.sd` and the
stage-0 sources, so a stale compiler cannot be measured by accident. It is built
into one shared place, `scratch/seedc-native` with its cache in
`scratch/seedc-cache`, because the artifact is identified by content and every
private copy of that cache costs a nine-minute bootstrap for the same bytes.
`SEED_NATIVE_CACHE` moves the cache; `SEEDC_NATIVE` points at a binary you built
elsewhere, which is recorded as untraceable and refused by `--strict`.

The commit is not the engine's identity: an edit to a dirty worktree leaves it
where it was. So every run also stamps the compiler chain this tree contains —
`bootstrap/*.c`, `bootstrap/*.h`, `bootstrap/Makefile`,
`compiler/seedc.sd` and `tools/seed/seedbuild.sd`, names and bytes, the same
set `coldchain.sh` proves — and a record whose stamp is not this tree's is
refused by `--strict` and refused by `--write` — numbers measured by an engine
nobody has checked out cannot be recorded as if they described the code next
to them. (Until 2026-11-09 the stamp covered `prototype/*.py` and the
interpreter version, because the interpreted rows were then what it had to
name; those rows are retired and the stamp was re-anchored with them.)

## Variants: what an optimisation has to be worth

`corpus/` answers the question "how fast is this program". `variants/` answers a
sharper one: "is the compiler taking a win that is plainly there". A variant has
the same observable output as its corpus program, written so that no
optimisation is needed to get the good code: `collatz/shift.sd` spells `v / 2`
and `v % 2` as `v >> 1` and `v & 1`, `collatz/nocall.sd` inlines the callee, and
`collatz/c_shift.c` is the C pair, where gcc already makes the two identical.

`codegen.sh` compiles each pair with the *same* compiler and asserts two things
about it. On the bytes: a program whose constant divisors are all powers of two
must contain no divide, and `sort` - whose `% 251` is not one - must still
contain one. That second half is the negative control: without it, the byte test
passes just as happily on a compiler that never optimises. On the time: the
hand-spelled program must not be more than `SPELL_BOUND` times faster than the
idiomatic one, which is how you notice that a rule worth 3.28x has stopped being
worth anything.

```
bash experiments/comparative/codegen.sh                      # gate
SEEDC_NATIVE=/path/to/a/compiler/without/the/idiom \
    bash experiments/comparative/codegen.sh                  # proves it fails
```

The second form is the control that matters: measured with the stale `seedc`
this environment also has in `$XDG_CACHE_HOME`, the byte claim fails (the
divides are back) and the timing claim fails at **3.09x**, while the C pair still
costs the same 1.00x - which is what localises the difference to seed-core's
codegen rather than to the benchmark. A gate that cannot fail is not evidence.

## Adding a workload

1. Write the reference sources under `corpus/<name>/{c,rust,go,zig,seed}/`. A
   numeric workload reads `n` from stdin; a text workload reads the generated
   input from stdin. They must print the same lines in the same order, with
   the same work. Ratios only mean something if the work is the same work.
2. Add `expected_<name>` to `reference.sh` in a shape no target uses, and a
   published value for it to `reference.sh --selftest` if one exists. Text
   workloads take the input file as the third argument.
3. Add the workload to the arrays in `measure.sh`
   (`MWL_NAMES`, `MWL_N`, `MWL_PARITY`, `MWL_TIMEOUT`, `MWL_TIERS`,
   `MWL_KINDS`, in that order). `MWL_PARITY` is the reduced size `--quick`
   measures at, so keep it small; `MWL_KINDS` is `numeric` or `text`.
4. Name the workload and any new target in
   [`docs/BENCHMARKS.md`](../../docs/BENCHMARKS.md): the tables
   between the markers are generated, the lists above them are not, so the
   prose is the only place a new name is written by hand — and nothing checks
   it against the harness.
5. `run.sh --only <name>` and check the row agrees before trusting a ratio.
   Keep `COMPARATIVE_RESULTS` pointed at a scratch file if you want the
   recorded baseline left alone; a narrowed run does not write the document.

Two rules the corpus follows and you should not break: the answer must be
computable independently of the program being measured, and nothing may be
timed before it has been verified once.
