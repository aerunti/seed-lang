# Roadmaps for the current seed-lang variant

Status: active index · Baseline: `seed-lang` **0.1.5-alpha** (2026-12-02) ·
Authority: [`../ROADMAP.md`](../ROADMAP.md) remains the single source of truth
for current priorities and release claims.

This directory re-expresses the historic roadmaps that lived in the old
`seed-a` workspace for the **current** `seed-lang` repository
(<https://github.com/aerunti/seed-lang>, <https://seed-lang.com>). They are
reimplementation plans, not ports: the old LLVM/C23 compiler, the `grove`
library namespace, `.sdi` interfaces, generics, traits and the old tooling do
not exist here and are not carried over.

Where an original roadmap says `grove/libs/X`, read `seed-libs/X`. Where it says
`seed/compiler/llvm`, read `compiler/*.sd` plus the C11 `bootstrap/`. Where it
assumes a feature the current language does not have, the gate is rewritten
around the actual surface in [`../spec/surface.txt`](../spec/surface.txt) and
[`../spec/target-abi.txt`](../spec/target-abi.txt).

## What "reimplemented" means here

1. **Start from the current contract.** Every plan is written against the 23
   keywords, 12 type names, 25 safe builtins, 7 unsafe builtins and the
   separately counted target ABI (37 names). A gate that needs a new language
   name must first pass the core feature process in `ROADMAP.md` and
   `docs/DECISIONS.md`.
2. **No resurrection of old code.** The old compiler, Grove packages and
   `.sdi` artifacts are reference material only. A track that needs one of
   those concepts must express it in `seed-libs` or decline the track.
3. **Evidence over prose.** A gate closes only with an executed command on a
   named target, recorded in the repository (gate log, baseline file or test).
   Percentages and demos do not close gates.
4. **Core before products.** Platform breadth, GUI, games, mobile and AI are
   optional validation tracks under priority 6 of `ROADMAP.md`. They may expose
   core gaps, but they cannot make a release claim on behalf of the language.
5. **One target at a time.** Linux x86-64 is the reference; Windows x86-64 is a
   supported subset (beta); macOS arm64/x86-64 are named slices. A new target
   is a vertical slice (compiler + runtime + libraries + install + consumer),
   never a compiler-only smoke test.

## Baseline that every roadmap must respect

| Area | Current state |
|---|---|
| Compiler | Self-hosted `compiler/seedc.sd`; C11 stage-0 `bootstrap/`. Emits static x86-64 ELF by default, PE/COFF with `windows`, Mach-O slices with `macos-arm64` / `macos-x86-64`. |
| Language | No GC, no manual `free` in safe code, no borrow checker, no traits/generics/closures/inheritance. Ownership + move-only resources + call-scoped `ref`. `unsafe` for raw memory, MMIO, FFI and `syscall`. |
| Memory | Arena allocation, scope cleanup, `mem_live`/`mem_peak`. Deterministic logical release; physical reuse is tested separately. |
| Concurrency | Structured `spawn`, `parallel for`, scoped task marks, join-last and `task_join_any`. No async/await. |
| Tooling | `seed new/init/check/build/run/test/pkg`; local path dependencies only; content-addressed source store on Linux/macOS; no registry or version solver. |
| Libraries | Sibling `seed-libs` (30 packages on Linux, 30 macOS, 21 Windows). Starter consumer set is `text`, `cli`, `fs`; `scan` is specialised; `json` is experimental. |
| Platforms | Linux x86-64 reference. Windows x86-64 supported subset (beta), PowerShell 7 only, local-path dependencies. macOS arm64 native M1/M2/M3 slice; macOS x86-64 core + files/sockets/tasks/FFI slice. ARM64 Linux/Windows, Android and iOS are planned. |
| Evidence | `make gates-fast`, `make gates-broad`, `make gates` (full), `make install-check`, `make libs`; macOS and Windows have their own gate scripts. |
| Release | `0.1.5-alpha`; unsigned artifacts; alpha has no compatibility promise beyond the release notes. |

## Track index

### Core and release (can change the product contract)

| Roadmap | Purpose | Status |
|---|---|---|
| [`roadmap-core.md`](roadmap-core.md) | Consolidated language/compiler/tooling/library priorities. Replaces the old `ROADMAP.md` copy. | Active, canonical companion |
| [`roadmap-pre-alpha.md`](roadmap-pre-alpha.md) | Release contract, onboarding cohort, diagnostics, stability and evidence gates. | Active gate set |
| [`roadmap-surface-v2.md`](roadmap-surface-v2.md) | Future language-surface changes under the current budget and consumer rule. | Active proposal |
| [`roadmap-self-hosted.md`](roadmap-self-hosted.md) | Bootstrap parity, fixed point and self-host evidence continuity. | Maintenance (already achieved) |
| [`roadmap-self-hosted-adjustment.md`](roadmap-self-hosted-adjustment.md) | Historic adjustment ledger for the old self compiler. | Retired / mapping only |
| [`roadmap-windows.md`](roadmap-windows.md) | Windows x86-64 supported subset and parity work. | Active (beta) |

### Tooling and applications (demand-driven)

| Roadmap | Purpose | Status |
|---|---|---|
| [`roadmap-cli.md`](roadmap-cli.md) | `seed-libs/cli` schema, help, completion, config, process execution. | Planned |
| [`roadmap-tui.md`](roadmap-tui.md) | Terminal session, input, surface, layout, widgets and PTY tests. | Conditional |
| [`roadmap-sc.md`](roadmap-sc.md) | `seed-commander` file manager built on the TUI stack. | Conditional app |
| [`roadmap-ssh.md`](roadmap-ssh.md) | Native SSHv2 client and `wsh`, crypto in Seed. | Conditional |
| [`roadmap-web-automation.md`](roadmap-web-automation.md) | Native HTTP, crawler and headless-browser driving. | Conditional |

### UI, media and platforms (conditional product tracks)

| Roadmap | Purpose | Status |
|---|---|---|
| [`roadmap-desktop.md`](roadmap-desktop.md) | WebView-first desktop applications. | Conditional |
| [`roadmap-gui-native.md`](roadmap-gui-native.md) | Seed-owned adaptive UI framework and renderer backends. | Experimental |
| [`roadmap-game.md`](roadmap-game.md) | SDL3-based game stack, 2D first, audio and assets. | Conditional |
| [`roadmap-mobile.md`](roadmap-mobile.md) | Android/iOS platform slice and portable mobile services. | Planned |
| [`roadmap-ios.md`](roadmap-ios.md) | Apple-only iOS vertical slice after desktop macOS. | Planned |
| [`roadmap-wasm.md`](roadmap-wasm.md) | WebAssembly targets and capability gating. | Planned |

### AI and research (optional, isolated from release claims)

| Roadmap | Purpose | Status |
|---|---|---|
| [`roadmap-ml.md`](roadmap-ml.md) | CPU-first tensor/ML base and optional accelerators. | Conditional |
| [`roadmap-llm.md`](roadmap-llm.md) | Small seed-native decoder, training and inference. | Conditional |
| [`roadmap-llm-25m.md`](roadmap-llm-25m.md) | 25M-parameter three-level model, from scratch. | Conditional |
| [`roadmap-distill-llm.md`](roadmap-distill-llm.md) | Corpus, distillation, students for Seed coding. | Conditional |
| [`roadmap-inference.md`](roadmap-inference.md) | `seed-infer` engine and OpenAI-compatible serving. | Conditional |
| [`roadmap-seed-harness.md`](roadmap-seed-harness.md) | Minimal local agent harness (N1–N4 loops). | Conditional |
| [`roadmap-critical-path.md`](roadmap-critical-path.md) | Contracts and dependency order across the AI tracks. | Coordination |

## Source mapping

| Original (`seed-a`) | Current version here |
|---|---|
| `ROADMAP.md` | [`roadmap-core.md`](roadmap-core.md) |
| `roadmap-pre-alpha.md` | [`roadmap-pre-alpha.md`](roadmap-pre-alpha.md) |
| `roadmap-surface-v2.md` | [`roadmap-surface-v2.md`](roadmap-surface-v2.md) |
| `roadmap-self-hosted.md` | [`roadmap-self-hosted.md`](roadmap-self-hosted.md) |
| `roadmap-self-hosted-adjustment.md` | [`roadmap-self-hosted-adjustment.md`](roadmap-self-hosted-adjustment.md) (retired) |
| `roadmap-windows.md` | [`roadmap-windows.md`](roadmap-windows.md) |
| `roadmap-cli.md` | [`roadmap-cli.md`](roadmap-cli.md) |
| `roadmap-tui.md` | [`roadmap-tui.md`](roadmap-tui.md) |
| `roadmap-sc.md` | [`roadmap-sc.md`](roadmap-sc.md) |
| `roadmap-ssh.md` | [`roadmap-ssh.md`](roadmap-ssh.md) |
| `roadmap-web-automation.md` | [`roadmap-web-automation.md`](roadmap-web-automation.md) |
| `roadmap-desktop.md` | [`roadmap-desktop.md`](roadmap-desktop.md) |
| `roadmap-gui-native.md` | [`roadmap-gui-native.md`](roadmap-gui-native.md) |
| `roadmap-game.md` | [`roadmap-game.md`](roadmap-game.md) |
| `roadmap-mobile.md` | [`roadmap-mobile.md`](roadmap-mobile.md) |
| `roadmap-ios.md` | [`roadmap-ios.md`](roadmap-ios.md) |
| `roadmap-wasm.md` | [`roadmap-wasm.md`](roadmap-wasm.md) |
| `roadmap-ml.md` | [`roadmap-ml.md`](roadmap-ml.md) |
| `roadmap-llm.md` | [`roadmap-llm.md`](roadmap-llm.md) |
| `roadmap-llm-25m.md` | [`roadmap-llm-25m.md`](roadmap-llm-25m.md) |
| `roadmap-distill-llm.md` | [`roadmap-distill-llm.md`](roadmap-distill-llm.md) |
| `roadmap-inference.md` | [`roadmap-inference.md`](roadmap-inference.md) |
| `roadmap-seed-harness.md` | [`roadmap-seed-harness.md`](roadmap-seed-harness.md) |
| `roadmap-critical-path.md` | [`roadmap-critical-path.md`](roadmap-critical-path.md) |

## Shared gate vocabulary

| Gate | Meaning |
|---|---|
| **G0 Contract** | The interface, limits, failure model and evidence command are written and reviewed. No implementation starts before this. |
| **G1 Vertical slice** | One consumer works end to end on Linux x86-64 through the installed `seed` workflow. |
| **G2 Negative controls** | Refusals, malformed inputs, exhaustion, cancellation and cleanup have executable tests. |
| **G3 Platform slice** | Windows and/or macOS run the same slice and record target-specific limits; no compiler-only claim. |
| **G4 Hardening** | Repeatable stress, fault injection, resource bounds and performance records on the supported matrix. |
| **G5 Promotion** | Documentation, changelog, release note and a real consumer agree; the gate can be cited by name. |

Every roadmap below uses its own local gate names, but maps its final gate to
this vocabulary. A track that cannot supply G1 and G2 has no promotion path.

## Rules for adding or changing a roadmap

1. Open with the current baseline and the exact non-goals inherited from
   `ROADMAP.md`; do not restate old completion percentages.
2. Name the language, runtime, library and platform dependency of every gate.
3. Prefer one executable consumer over a catalogue of packages.
4. Never add a language feature to avoid a library design choice.
5. Keep source, tests, docs and site claims in sync; `make docs` and
   `make gates-fast` are the minimum local checks.
