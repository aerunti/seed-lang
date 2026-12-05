# Pilots E3/E4/E5 — measurement and decision

Status: bounded E3/E4/E5 subsets stay **frozen**. The measured reduction does
not reach the 20% gate in any pilot, and the one form that would reach it (a
generic `Stack[T]`) is currently refused.

Run: `SEEDC=... bash run_pilots.sh` (Linux) or with
`SEED_TEST_TARGET=macos-arm64`. Every runnable pilot compares exact stdout and
checks `mem_live() == baseline`; the generic E3 form is an expected refusal.

Platform note: `macos-arm64` refuses function values (E4) and closures (E5) by
design, so `e4_fold_value` and `e5_closure` are reported as SKIP there while
`e4_fold_loop`, `e5_plain`, `e3_stack_concrete` and the generic E3 refusal run.
That asymmetry is itself part of the case against expansion on that target.

## Measurements

Production lines exclude blank lines and comment lines.

| Pilot | Lines | Result |
|---|---:|---|
| E3 `e3_stack_concrete.sd` — StackInt + StackStr duplicated | 47 | runs, `mem_live` baseline |
| E3 `e3_stack_generic.sd` — `Stack[T]` reused for int and string | 30 | **refused**: `unknown generic type argument 'T'` |
| E4 `e4_fold_value.sd` — one `fold` + named steps (`add`, `mul`, `max`) | 34 | runs, same result |
| E4 `e4_fold_loop.sd` — one explicit loop per reduction | 33 | runs, same result |
| E5 `e5_closure.sd` — captured `limit` in a local closure | 26 | runs, same result |
| E5 `e5_plain.sd` — comparison written in place | 22 | runs, same result |

Derived:

- **E3**: the generic form would remove 17 lines (47 → 30, −36%) and reuse one
  stack, but the compiler rejects `Stack[T] { items: List[T]() }` inside a
  generic function: `unknown generic type argument 'T'`. With the bounded
  subset the measured reduction is 0%.
- **E4**: 34 vs 33 lines (+1). The shared `fold` pays for itself only when the
  reduction list is long or reused across modules; this pilot does neither.
- **E5**: 26 vs 22 lines (+4). Capturing an `int` threshold does not remove
  code here; a callback-position closure (not in E5.1) would be needed for a
  reusable sort, and that is a separate expansion.

## Decision

Freeze **E3.1–E3.4**, **E4.1** and **E5.1** as the final documented subsets. Do
not start Phase 4 (E4.2/E5.2/E3.5) now:

1. No pilot reaches a ≥20% reduction with the current subsets.
2. The only pilot above the gate (E3, −36%) depends on expanding generic struct
   literals inside generic functions, i.e. exactly the expansion the gate is
   meant to justify with a real consumer; none exists yet.
3. `mem_live` is at the baseline in every runnable pilot, so the bounded forms
   do not leak; freezing does not hide a correctness cost.

Revisit only with a concrete library consumer (for example a container library
that instantiates the same stack for several element types) and a measured
before/after diff.
