# Seed Core roadmap — current-variant reimplementation

Status: active · Baseline: `0.1.5-alpha` · Supersedes the old workspace
`ROADMAP.md` for planning purposes. [`../ROADMAP.md`](../ROADMAP.md) remains the
public statement; this file is its implementation-facing companion.

## Objective

Keep Seed a small systems language that people can learn, use for real work and
trust. The order is deliberate:

```text
language + compiler trust -> everyday workflow -> small library base
  -> release contract and users -> platform demand -> product validation
```

The old workspace optimized for ecosystem breadth and LLVM/self-host parity.
The current repository already has a self-hosted compiler and a small library
base, so this roadmap starts after those achievements and plans only what is
still missing. It does not re-plan the reconstruction.

## Current baseline

- Self-hosted compiler in `compiler/`; C11 stage-0 in `bootstrap/`; static
  x86-64 Linux ELF by default, PE/COFF and Mach-O slices available.
- Surface frozen by `spec/surface.txt` (23 keywords, 12 types, 27 safe
  builtins, 7 unsafe builtins) and `spec/target-abi.txt` (43 target names).
- `seed` project workflow, local path dependencies, source store on
  Linux/macOS, lock file, install scripts and release artifacts.
- `seed-libs` starter set (`text`, `cli`, `fs`) exercised by `sortfield`;
  HTTP/HTTPS, DNS, crypto and database clients exist but are not the core
  contract.
- Linux reference gates, Windows beta gates, macOS arm64/x86-64 slices.

## What is explicitly not replanned

| Old item | Disposition here |
|---|---|
| LLVM/C23 compiler and its 40+ gates | Does not exist in this repository. The self-hosted compiler is the only implementation. |
| `grove` corpus and package promotion | Replaced by `seed-libs`; a package is promoted only through a real consumer. |
| `.sdi`, HIR/MIR/low-MIR verification chain | Not present. Equivalent evidence is compiler/bootstrap parity, fixed point and generated-image goldens. |
| Generic/trait/closure/inheritance work | Not in the language contract. Reopen only through the core feature process. |
| Old self-hosting ladder | Already achieved. Only regression evidence and bootstrap maintenance remain. |

## Gates

### C0 — Preserve the language/compiler contract

Keep `docs/LANGUAGE.md`, `spec/grammar.ebnf`, `spec/surface.txt`,
`spec/budget.json`, `spec/target-abi.txt`, the checker and the tests in
agreement.

- Every diagnostic has a test and a stable exit path.
- Positive and negative native cases; mutation controls for safety refusals.
- Compiler/bootstrap parity on the supported subset.
- Memory, ownership, task and arena gates stay green.
- New surface needs a real consumer, a budget decision and a regression case.

**Exit:** `make docs`, `make gates-fast` and the relevant native gates pass on a
clean checkout; `make gates` passes when the change touches bootstrap or
self-host behavior.

### C1 — Make the installed workflow dependable

The project commands are the product surface. Harden them before adding
breadth.

- Clear errors for invalid manifests, missing imports, lock drift, failed
  programs and repeat builds.
- Predictable cache and store behavior; no silent network or dependency script.
- Installation, upgrade and uninstall instructions verified from a clean
  prefix.
- One installed-project consumer (`sortfield`) and one library consumer
  (`kind = "lib"`) stay green.

**Exit:** `make install-check`, `make libs` and a fresh temporary-prefix
walkthrough succeed with no repository-internal knowledge.

### C2 — Keep the starter library set small

`text`, `cli` and `fs` are the supported starter set. `scan` stays
specialised; `json` remains experimental until its parser and error contract
mature.

- Each promoted package has a documented API, focused tests, a real consumer
  and a platform statement.
- No package is added because another language has it.
- Library gaps are reported as language/compiler gaps only when a real
  consumer proves it.

**Exit:** the starter set and its consumer pass on Linux; Windows and macOS
statements are explicit, including packages that are refused.

### C3 — Publish a release contract

- Alpha compatibility policy, versioning, changelog, checksums and signing
  state.
- Known limitations and target matrix published with each release.
- A small external pilot (people who did not build the compiler) completes a
  useful project and records blockers.
- Regressions have owners and dispositions before the audience grows.

**Exit:** a fresh-machine walkthrough from the published site succeeds; no
release-blocking correctness or data-loss defect is open; pilot findings are
closed or explicitly deferred.

### C4 — Grow platforms only against demand

Order remains macOS arm64, macOS x86-64, Linux arm64, Android, iOS; WebAssembly
is a candidate. Windows x86-64 remains the supported subset.

- A target ships as a vertical slice: ABI, runtime, relevant `seed-libs`,
  install, real consumer and gates.
- No target is called supported from a compiler-only smoke test.
- Signing and distribution are part of the slice.

**Exit:** the target matrix, clean build, runtime/library tests, install and
consumer pass on the target; limits are documented.

### C5 — Use applications as validation, not scope

One or two reference projects exercise the supported language and libraries.
The optional tracks in this directory (CLI, TUI, desktop, GUI, games, mobile,
web automation, SSH, AI) may start when a user or concrete case exists. They
must report the core gap they hit rather than work around it silently.

**Exit:** each reference project builds and tests through the installed
workflow with visible dependencies and platform limits.

### C6 — Measure before optimizing

Performance work follows a measured user-visible gap.

- Attribute cost to language, compiler, backend/runtime, library or workload.
- Preserve output bytes where the measurement is about codegen.
- Record command, host, toolchain, output, time and RSS.
- Never trade correctness or safety for a benchmark rank.

**Exit:** a reproducible record exists and the change either closes the gap or
is reverted.

## Active focus

1. Contract agreement and safety/memory defects.
2. Installed workflow and onboarding accuracy.
3. `text`/`cli`/`fs` stability through the installed consumer.
4. Release contract and pilot.
5. Optional web/HTTP track only as an experimental consumer of the library
   base.

## Working rules

- Attribute every limitation before fixing it.
- New language names need a consumer, a budget decision and evidence.
- Freeze public behavior before a release or cohort.
- Treat self-hosting as compiler evidence, not as a substitute for user
  workflows.
- Keep the site, README, docs and gates describing the same release.

## Commands

```sh
make gates-smoke     # docs/spec/budget/surface audit
make gates-fast      # core corpus + surface + installed toolchain
make gates-broad     # complete behavior matrix without cold chain
make gates           # full: broad + cold chain + compiler + self-host + seedbuild
make install-check   # installed compiler and project workflow
make libs            # sibling seed-libs tests and CLI consumer
```

See [`../docs/DEVELOPMENT.md`](../docs/DEVELOPMENT.md),
[`../docs/TOOLS.md`](../docs/TOOLS.md) and
[`../docs/BENCHMARKS.md`](../docs/BENCHMARKS.md).
