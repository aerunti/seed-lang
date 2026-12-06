# Self-hosting adjustment ledger — current-variant disposition

Status: **retired / mapping only** · Baseline: `0.1.5-alpha`.

The old `roadmap-self-hosted-adjustment.md` tracked `ADJ-*` repairs inside the
old `compiler/self` harness: task manifests, leaf-ownership checks, `.sdi`
divergences, HIR-cache replay, parity counts and a quadratic-frontend
investigation. None of that harness exists in `seed-lang`. This file records
which lessons still apply and which items are closed by architecture.

## Disposition of the old items

| Old item | Disposition in `seed-lang` |
|---|---|
| ADJ-0.x task manifest, leaf ownership, one-command verify | Not applicable. The current gates are Make targets and per-target scripts; there is no task-card manifest to repair. |
| ADJ-0.4/0.5/0.7 HIR/semantic cache replay defects | Closed by architecture: there is no `.sdi`/HIR cache layer. The current build cache is keyed by source/toolchain inputs and is exercised by `seedbuild`. |
| ADJ-1.x resolver regressions and textual heuristics | Not applicable. The current checker has its own tests; any regression belongs to core C0/C1. |
| ADJ-2.x evidence model, mirrored numbers, host provisioning | Lesson retained: one source of truth for counts, host identity and commands. The current rule is in `roadmaps/README.md`. |
| ADJ-3.x `.sdi` import classification and stdlib universe | Replaced by the module/import gate `S1` in `roadmap-surface-v2.md`. |
| ADJ-3.3 monotone self-check allowlist | Replaced by `gates`/`gates-fast` coverage and explicit target refusals. |
| ADJ-4.x quadratic frontend performance | Re-scoped as `SH3` in `roadmap-self-hosted.md`; measure before changing the DAG. |
| Old `compiler/self` harness | Historic reference only. Do not import it. |

## Lessons that still bind

1. **A green subset can hide a broken path.** Name the exact command and target
   that ran; do not infer from a smaller suite.
2. **Cache correctness is part of correctness.** If a warm cache can change a
   verdict, the cache key is wrong.
3. **Parity needs direction.** A native-only accept and a native-only reject
   are different defects; both need an owner.
4. **Evidence must not be mirrored by hand.** Generate counts or link the
   runner; a copied number is stale immediately.
5. **Performance claims need a term, not a feeling.** Identify the residual
   cost before changing the pipeline.

## Current checks that replace the old harness

```sh
make gates-smoke       # contract/spec/docs
make gates-fast       # compiler corpus and installed toolchain
make gates-broad      # behavior matrix
make gates            # cold chain, compiler, self-host, seedbuild
make install-check    # installed workflow
```

Per-target evidence lives in the relevant scripts under `tests/` and in
`BUILDING.md`. There is no separate adjustment gate to close.

## Non-goals

- Recreating the old task-card validator or `.sdi` schema.
- Keeping a parallel evidence ledger for a compiler that no longer exists.
- Reopening old card names to preserve historical labels.
