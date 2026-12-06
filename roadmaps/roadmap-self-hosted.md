# Self-hosting continuity roadmap

Status: maintenance track · Baseline: `0.1.5-alpha` · The current repository is
already self-hosted; this plan preserves that property and records its evidence.

The old `roadmap-self-hosted.md` planned an LLVM-first migration from a C23
compiler to a Seed compiler, with an `.sdi`/HIR/MIR verification chain. The
current repository started after that cutover: `compiler/seedc.sd` is the
Seed compiler, `bootstrap/` is the C11 stage-0 bootstrap, and the emitted images
are produced by the Seed compiler. Rebuilding the old ladder would be wasted
work. The remaining question is narrower: **does the self-hosted path stay
reproducible, honest and recoverable?**

## Current baseline

- `bootstrap/` builds `seed0` from C11.
- `seed0` builds the Seed compiler `seedc.sd`.
- `seedc` builds itself and the test corpus.
- `gates` includes the cold chain, compiler, self-host and `seedbuild`; `gates-fast`
  and `gates-broad` reuse the shared toolchain.
- Linux x86-64 is the reference; Windows x86-64 self-host and macOS x86-64
  fixed point have their own scripts.
- Bootstrap parity is checked by `seed0-diff`, which compares the emitted
  corpus against recorded image hashes.

## What is not replanned

| Old item | Reason |
|---|---|
| SH0–SH21 LLVM deployment ladder | The compiler is already Seed; there is no LLVM product backend to replace. |
| `.sdi`, checked HIR/MIR/low-MIR, native machine IR | Not present in this architecture. Equivalent evidence is the compiler/bootstrap parity and emitted-image goldens. |
| Native linker/archiver replacement | The compiler owns ELF/PE/COFF/Mach-O writers; no external linker for Seed-only code. |
| Generic/trait spec work | Not in the language. |
| Old `compiler/self` harness and SH manifests | Historic workspace only. |

## Gates

### SH0 — Reproducible cold chain

- `make cold-chain` builds `cc -> seed0 -> S1` and verifies the self-check.
- Build inputs, compiler version, commit and artifact hashes are recorded.
- No artifact or cache is required to reproduce the chain.
- A failed cold build reports the stage and the input that failed.

**Exit:** the cold chain passes from a clean checkout on the documented host;
the log is attached to the release record.

### SH1 — Fixed point and parity

- `seedc` compiles itself to a fixed point on Linux and the recorded macOS
  slice; S2 and S3 compare byte-identically where the target promises it.
- `seed0-diff` compares the corpus against the recorded goldens.
- Re-anchoring a golden requires the recorded stdout/exit behavior to be
  unchanged and the layout change to be reviewed.
- A false accept (native accepts what bootstrap rejects) is a release blocker;
  a false reject is a defect with an owner.

**Exit:** `make gates` (or the target's documented equivalent) passes; the
fixed-point identity and parity counts are recorded.

### SH2 — Bootstrap maintenance

- Keep the stage-0 subset aligned with the language source; no feature lives
  only in one compiler without an explicit refusal.
- UTF-8 BOM, diagnostics, path handling and Windows PowerShell behavior stay in
  sync between `bootstrap/` and `compiler/`.
- The bootstrap stays small enough to audit; new builtins need a consumer and a
  decision record.

**Exit:** positive/negative fixtures pass through both compilers; unseen
constructs fail with the same contract.

### SH3 — Self-host performance and resources

- Measure cold bootstrap, self-compile and corpus time on the reference host.
- Separate compiler cost from test-orchestration cost.
- Bound memory growth; a compiler OOM is an infrastructure failure with a
  documented message.
- Optimize only measured hot paths; preserve output bytes for codegen changes.

**Exit:** a record exists for cold and warm runs; a regression is visible in
the release gate.

### SH4 — Recovery and release

- A release can be rebuilt offline from the tagged source and recorded inputs.
- A broken compiler build can fall back to the last known-good stage-0 and
  release artifact without rewriting history.
- Windows and macOS self-host evidence is regenerated when the host or target
  changes.
- The release notes state which self-host evidence was actually run.

**Exit:** a rollback/recovery drill succeeds; the release record lists the
evidence and the unrun items explicitly.

### SH5 — Documentation and onboarding

- `docs/DEVELOPMENT.md`, `BUILDING.md`, `REQUIREMENTS.md` and the scripts agree
  on commands and prerequisites.
- A new contributor can build the bootstrap, the compiler and a hello program
  without reading compiler internals.
- The self-host story is stated as evidence, not as a maturity claim.

**Exit:** a fresh-user walkthrough completes; every command in the guide is
executed by a gate or the walkthrough.

## Commands

```sh
make -C bootstrap seed0
make cold-chain
make gates
make install-check
```

Per-target self-host scripts live in `tests/` (`macos_x86_64_selfhost.sh`,
PowerShell gates on Windows).

## Non-goals

- Reintroducing LLVM or a second semantic compiler.
- A native machine-code backend, linker or package manager as a self-host
  prerequisite.
- Byte-identical parity where only behavioral parity is promised.
- Treating self-hosting as proof of user-workflow correctness.

## Risks

| Risk | Mitigation |
|---|---|
| Bootstrap drifts from the Seed compiler | Shared fixtures, documented refusals, parity gates |
| Goldens are re-anchored casually | Review rule and preserved stdout/exit controls |
| Cold chain becomes slow or fragile | Measure each stage; record the host and inputs |
| Only Linux self-host is exercised | Per-target scripts and explicit unrun notes |
| Maintenance work blocks feature work | This is a continuity track, not a feature gate |
