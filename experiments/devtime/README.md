# Development-time bench

This directory measures **time to deliver a specification**, not runtime. It
answers a different question from `docs/BENCHMARKS.md`: how long the same
executor (an LLM session, or a developer) takes to implement, test and document
the same frozen task in C, Go, Rust and Seed, including build and test cycles.

The 2026-12-05 record is in [RESULTS.md](RESULTS.md) and summarised in
[`docs/BENCHMARKS.md`](../../docs/BENCHMARKS.md#development-time-record-2026-12-05).
The friction points found by that run are in [FRICTION.md](FRICTION.md) and have
executable repros in [`friction/`](friction/).

## What is here

```
spec/SPEC.md        frozen contract (logstats CLI, output, exit codes)
spec/ENVIRONMENT.md toolchains, build contract, per-language notes
spec/cases/         22 acceptance cases (inputs + expected bytes)
spec/perf.expected  expected output for the 100k-line performance case
harness/            acceptance, performance, measurement and status scripts
impl/c|go|rust|seed four reference implementations of the same spec
friction/           minimal repros for the language gaps found by the bench
PROTOCOL.md         how to run a new development-time session
RESULTS.md          the recorded session times and measurements
```

## Running the acceptance harness

From the repository root:

```sh
make bench-devtime          # build and check the Seed implementation
make bench-devtime-all      # C, Go, Rust and Seed (all toolchains required)
```

Or directly:

```sh
bash experiments/devtime/harness/run.sh seed
bash experiments/devtime/harness/run.sh c go rust seed
bash experiments/devtime/harness/status.sh
```

## Requirements

- A Linux host (the Seed `build.sh` creates temporary symlinks).
- The repository's `.build/seedc` (`make toolchain`) and the sibling
  `../seed-libs` checkout for the Seed entry.
- `gcc`, `go`, `rustc` and `python3` for the other entries and for the
  performance oracle input. The harness does not use a Python oracle: the
  expected outputs are committed in `spec/`.

## What it does and does not measure

- **Measures:** wall-clock time to delivery (recorded externally), build cold
  and warm, acceptance-suite time, 100k-line runtime, source/test/README size.
- **Does not measure:** developer productivity in general. One LLM session or
  one person is an anecdote; read [PROTOCOL.md](PROTOCOL.md) before quoting a
  ratio. Runtime ratios belong to `docs/BENCHMARKS.md`, not here.
