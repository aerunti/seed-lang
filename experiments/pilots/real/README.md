# Real-consumer pilots E3/E4/E5

These replace the simplified stand-ins with the consumers named in the plan:
`seed-libs`'s `FsOut`, `flat_tree` and `sortfield`. Run:

```sh
SEEDC=./.build/seedc bash experiments/pilots/real/run_real_pilots.sh
```

Positive cases compile and compare exact stdout (and `mem_live() == baseline`).
The target forms the bounded subsets cannot express are expected refusals with
a recorded diagnostic: the measurement says exactly which wall was hit.

## E3 — `Stack[T]` over `int` and `FsOut`, reused by two modules

| Form | Files | Production lines |
|---|---|---:|
| Concrete `StackInt` + `StackFs` (List/`FsOut`), module A and B | `e3_concrete_lib.sd`, `e3_consumer_a.sd`, `e3_consumer_b.sd`, `e3_stack_fsout_baseline.sd` | 53 |
| `pub struct Stack[T]`, same two consumers using `s.items` directly | `e3_generic_struct_lib.sd`, `e3_generic_struct_a.sd`, `e3_generic_struct_b.sd`, `e3_stack_generic_struct.sd` | 32 |

Both run and print `30 2 true`: the int stack sums 30, the `FsOut` stack writes
two files in LIFO order, and `mem_live` returns to baseline. The generic struct
form removes **21 lines (40%)**, above the 20% gate.

Two limits are recorded, not hidden:

- `e3_stack_generic_fn.sd` — the ergonomic `pub fn stack_push[T](...)` API is
  refused: `unknown generic type argument 'T'`.
- `pub struct` was refused before this pilot (`only 'pub fn' is exported`), which
  blocked exporting the otherwise working generic struct. That was a surface
  bug against the grammar/docs; it is fixed in this slice and the pilot now
  compiles.

**E3 decision: keep E3.2 as validated.** The struct-only form pays for itself;
generic *methods/functions* over the container remain out because no consumer
needs them once the field operations are direct.

## E4 — fold in `flat_tree`

The shipped pair is 22 production lines:

```
flat_tree_preorder        23 lines (source span)
flat_tree_subtree_size     1 line
```

`e4_flat_tree_fold.sd` replaces them with one fold whose step must see the tree
and therefore must be a closure in callback position. It is refused:
`a closure cannot be passed as a value; call it directly in 'main'`. A named
step cannot capture `ref t`, and E4.1 has no `ref` parameters in `fn(...)`.

**E4 decision: freeze.** The real fold is not expressible; the pair stays.

## E5 — reusable sort in `sortfield`

`sf_sort` is 38 production lines and `sf_key` is 7 (45 total). `sf_sort`
already computes each line's key once into `keys`. The reusable form needs the
key function as a callback:

- `e5_sortfield_closure.sd` — a string-key closure is refused first:
  `closure parameters must be int in this slice`.
- `e5_sortfield_callback.sd` — an int-key closure is refused when passed:
  `a closure cannot be passed as a value; call it directly in 'main'`.

The real `sortfield` package still runs (the runner builds it and sorts by
field 1: `fig 1 / pear 2 / apple 3`), and `make libs` exercises it.

**E5 decision: freeze.** Callback closures are E5.2; even with them the key
pass is already once per line, so the 20% gate would not move.

## Decision after the real consumers

| Slice | Real-consumer measurement | Decision |
|---|---|---|
| E3.2 generic struct | 53 → 32 lines (−40%), drops equal | **keep / validated** |
| E3 generic functions (`Stack[T]` methods) | refused, `unknown generic type argument 'T'` | out; no consumer needs it |
| E4.1 fold over `flat_tree` | refused, closure cannot be passed | **freeze** |
| E5.1 sortfield callback | refused, closure params/values | **freeze** |

The only code change justified by this measurement is the `pub` surface fix
(`pub struct`/`enum`/`const`/`let` are accepted as the grammar already said).
