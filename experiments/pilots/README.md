# Pilots E3/E4/E5 — measurement and decision

Status: E3.2 is **validated** by the real-consumer run (`real/`): a
`pub struct Stack[T]` reused by two modules measures 53 → 32 lines (−40%).
E4.1 and E5.1 stay **frozen**: the real `flat_tree` fold and the sortfield key
callback are refused by the bounded subsets. The stand-ins below document the
method; the decision section was revised after the real run.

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

The stand-ins above established the method; the real-consumer run in
[`real/`](real/README.md) revised the answer:

- **E3.2 stays and is validated.** `pub struct Stack[T]` reused by two
  modules over `int` and `FsOut` measures 53 -> 32 production lines (-40%),
  with `mem_live` at baseline. `pub` on struct/enum/const/let was accepted by
  the grammar and is now parsed; generic *functions* over the stack remain
  out and no consumer needs them.
- **E4.1 stays frozen.** The real `flat_tree` fold needs a closure in callback
  position and is refused; the 22-line preorder/subtree_size pair stays.
- **E5.1 stays frozen.** A sortfield key closure is refused twice (string
  parameter, then passing the value), and the shipped sort already keys
  once per line.

Phase 4 (E4.2/E5.2/E3.5) still does not start; only E3.2 was validated by
a real consumer rather than expanded on speculation.
