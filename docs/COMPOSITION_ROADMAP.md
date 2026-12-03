# Composition roadmap

**Status:** implementation roadmap for the composition track. No dates: each
milestone is a gate, not a calendar commitment.
**Base:** `seed-lang` `e2eaca9f` (after `v0.1.5-alpha`), `seed-libs` `c86933d`.
**Branch:** `feat/composition-foundations` in both repositories.
**Worktrees:**
`C:\dev\seed-composition\lang` and `C:\dev\seed-composition\libs`.
The checkouts at `C:\dev\seed\lang` and `C:\dev\seed\libs` are untouched.

**Spec:** [COMPOSITION_SPEC.md](COMPOSITION_SPEC.md).
**Library migration:** `../seed-libs/COMPOSITION_MIGRATION.md`.

## 1. Order

The order is dependency-driven, not preference-driven:

```text
M0 baseline
  |
  v
M1 data model (C1 bytes, C2 nested, C3 indexing, C4 iteration, C5 main, C6 runtime)
  |
  +--> M2 modules (C7 target imports + namespaces)
  |
  v
M3 function values (C8) + sort_by (C9) + assignment ops (C10)
  |
  v
M4 std surface + pilot migration of seed-libs
  |
  v
M5 migration of the remaining glue/data libraries
  |
  v
M6 generics, only if the M4/M5 metrics fail
```

M2 can run in parallel with M1 after C3 because both change name resolution and
layout, but they must not be merged as one slice. M3 depends on M1 because
`sort_by` needs element layout and lvalues.

## 2. M0 — Baseline and target corpus

**Goal:** make the gap measurable before changing the language.

Deliverables:

- a corpus of 10-15 programs with identical output in the current Seed and the
  reference languages (C, Go, Rust, Zig), counted as non-blank/non-comment
  lines;
- two counts per program: app-only and delivered (app + required library
  lines);
- the current `mem_live`, compile-time and runtime baselines;
- a list of every workaround in the tree, with the file/line and the composition
  feature that would remove it.

Minimum corpus:

1. hello;
2. fizzbuzz;
3. average of a fixed array;
4. UTF-8 vowel count;
5. word count from a file;
6. sort lines by field (the `sortfield` core);
7. JSON field extraction;
8. HTTP static route;
9. file read/count/write with recoverable errors;
10. `List[Struct]` build/filter/print;
11. generic stack/map use;
12. target-specific module selection;
13. a CLI with 5 commands;
14. a parser/scan over a byte buffer;
15. a resource wrapper with cleanup.

The corpus is the oracle for every later milestone. A feature that does not
move at least one program or remove a documented workaround does not enter.

**Exit:** `docs/COMPOSITION_BASELINE.md` with the table and the workaround
inventory. No compiler changes.

**Affected files:** `docs/`, `tests/composition/` (new).

## 3. M1 — Data model and control

**Features:** C1 `bytes` fields, C2 nested containers, C3 indexing/lvalues,
C4 multi-word iteration/Map pairs, C5 `main` result forms, C6 runtime gaps.

### M1.1 C1 — `bytes` in struct fields

**Compiler:**

- `compiler/types.sd`: layout/copy/drop classification;
- `compiler/checker.sd`: field type acceptance, move/use rules;
- `compiler/cg_aggregates.sd`: struct copy/drop;
- `compiler/cg_memory.sd`: bytes drop inside aggregates;
- `compiler/runtime.sd`: recursive drop helper if needed.

**Tests:**

- `examples/` positive: construct/copy/mutate/drop/return/store in List;
- `tests/negative/`: use-after-move of a resource field, resource-in-struct;
- `tests/arena_reclaim/` or `mem_live` golden.

**Exit:** `db` can declare `DbValue { data: bytes }` in a prototype branch; no
hex encoding; `mem_live` returns to baseline.

### M1.2 C2 — Nested containers

**Compiler:**

- `compiler/types.sd`: recursive type argument/layout/drop;
- `compiler/checker.sd`: nested type acceptance, copyability;
- `compiler/cg_aggregates.sd`: nested list/map copy and drop;
- `compiler/runtime.sd`: recursive container drop.

**Tests:**

- `List[List[int]]`, `Map[string, List[string]]`, `List[Map...]` if allowed;
- copy independence, drop, bounds, `matrix[i][j]` read;
- negative: nested write in v1, resource copy.

**Exit:** `db` prototype uses `List[List[DbValue]]`; the flat-row index math
disappears from one consumer.

### M1.3 C3 — List/Map indexing and element lvalues

**Compiler:**

- `compiler/parser.sd`: index suffix already exists; resolve List/Map by type;
- `compiler/checker.sd`: addressability, `ref` element, alias rules, Map key;
- `compiler/cg_aggregates.sd` / `cg_expr.sd`: read/write/ref lowering;
- `compiler/cg_memory.sd`: write-back and borrow lifetime.

**Tests:**

- read/write `l[i]`, `l[i].field`, `ref l[i]` call, `m[k]`, `m[k] = v`;
- negative: resource list index, ref escape, two refs same root,
  nested write-back, Map ref;
- memory: no leak after write-back.

**Exit:** the compiler can replace at least 50 `let n = get(...); set(...)`
sites with `l[i].field =` or `ref l[i]`; the diff is behavior-identical.

### M1.4 C4 — Multi-word iteration and Map pairs

**Compiler:**

- `compiler/checker.sd`: allow `List[T]` for any copyable `T`; add `for k, v`
  pattern for Map;
- `compiler/cg_control.sd`: copy binding, pair iteration;
- `compiler/parser.sd`: two-identifier for header.

**Tests:**

- `for node in List[Node]`, `for k, v in Map`, empty, nested, mutation refusal;
- negative: resource list, mutate iterable.

**Exit:** `seedc` itself uses at least one `for node in nodes` and the output is
identical.

### M1.5 C5 — `main` result/exit

**Compiler:**

- `compiler/checker.sd`: allow `int` and `Result[void|int, string]` for main;
- `compiler/cg_function.sd`: entry/exit sequence and error print;
- `compiler/seedc.sd`: main validation.

**Tests:**

- Ok/Err exit codes, `?`, cleanup, return values;
- negative: params, duplicate, wrong result.

**Exit:** `sortfield` removes its `sf_run` wrapper or uses `main -> int` without
a behavior change.

### M1.6 C6 — Runtime gaps

**Compiler/runtime:**

- `runtime.sd`: `str(f64)` shortest round-trip;
- file read: `read`/`try_read` decision (language builtin vs `std.os`);
- `std/assert.sd` (new library);
- `parser.sd`/checker: const strings and constant array sizes.

**Tests:**

- float vectors and round-trip; read partial/EOF/bounds; assert; const
  strings/array sizes.

**Exit:** `db`/`json`/`log` prototypes stop converting floats/blobs to text only
to work around the runtime.

### M1 gate

- `make docs budget surface-audit`
- `make test-native control-native fuzz-native`
- `make r8`
- `make gates-fast`
- `make libs` (with the `seed-libs` worktree)
- M0 corpus re-run; report LOC/compile/runtime deltas.

## 4. M2 — Modules and targets

**Features:** C7 target-aware imports + qualified namespaces + enforced `pub`.

### M2.1 Target resolver

- `compiler/lexer.sd`/`parser.sd`: import path stays a string;
- `compiler/seedc.sd` / `tools/seed_compile.sh` / `tools/seedbuild.sh`:
  resolve `module/<target>.sd` before `module.sd`;
- `tools/seeddeps.sh` / `seed.toml`: optional manifest mapping;
- error message names target and tried paths.

**Tests:** linux/macos/windows/bare selection, fallback, missing target,
ambiguous match, cycle.

**Exit:** `io` has one public API; `io_macos.sd` is selected without copying
over `io.sd`; the macOS gate uses the same source tree.

### M2.2 Qualified names and `pub`

- `parser.sd`: `import "..." as alias;` (contextual `as`); qualified type/call
  references;
- `checker.sd`: per-module symbol tables, alias resolution, private visibility;
- `cg_*`/mangling: no collision for same-named functions in different modules;
- compatibility mode: unqualified names still resolve until the strict gate.

**Tests:** alias, default stem alias, collision, private symbol refusal,
duplicate unqualified error under strict mode, re-export absence.

**Exit:** `text`, `json`, `db` can drop at least one prefix family; two modules
with the same private helper name coexist.

### M2 gate

Same gates as M1, plus: `surface_audit` and `make libs` on Linux and macOS;
no source-level `when`/`cfg` keyword added.

## 5. M3 — Function values and sort

**Features:** C8 function references, C9 `sort_by`, C10 assignment operators.

### M3.1 C8 — function type and calls

**Compiler:**

- `parser.sd`: `fn(T1,T2)->R` type syntax; function name as expression;
- `types.sd`: function type; one-word value; copyability;
- `checker.sd`: assign/call/arity/type; restrictions (no capture, no `ref` in
  type, no `unsafe fn`, no compare/print);
- `cg_function.sd` / `cg_expr.sd`: indirect call ABI;
- `runtime.sd`: no new runtime; code pointer only.

**Tests:**

- assign/call, pass to a function, struct field, List element, comparator;
- negative: capture, ref param, unsafe fn, compare/print, wrong arity.

**Exit:** a non-capturing comparator works from `main`, from a struct field and
from a `List` element.

### M3.2 C9 — `sort_by`

**Compiler/std:**

- `std/sort.sd` (new): documented `sort_by`;
- compiler-known lowering or a target-ABI helper specialized by element size;
- stable merge/insertion; temporary allocation; O(n log n).

**Tests:**

- random vs reference for int/string/struct; stability; empty/singleton;
  adversarial comparator; 10k/100k performance; `mem_live` baseline.

**Exit:** `sortfield` core drops from the 40-line insertion sort to a
`sort_by` call; output and stability are identical.

### M3.3 C10 — assignment operators

- `lexer.sd`/`parser.sd`: `+=`, `-=`, `*=`, `/=`, `%=`, optional `++`/`--`;
- `checker.sd`: assignable target, int/string rules;
- `cg_expr.sd`: lower to assignment.

**Tests:** all operators, target forms, order, overflow, string concat,
negative bytes/resource/non-lvalue.

### M3 gate

Same gates as M1, plus `make r8-cold` and the M0 corpus. No closures, no
methods, no operator overloading.

## 6. M4 — Std surface and pilot migration

**Goal:** prove the new primitives pay for themselves in real libraries before
migrating everything.

Std (in `seed-libs`, not the core budget):

- `std/text`: split/join/trim/find/replace/parse/case, one canonical module;
- `std/fmt`: builder + fixed-arity helpers; no printf/varargs;
- `std/bytes`: BE/LE/varint/hex/base64 codecs;
- `std/sort`: `sort_by` wrapper + concrete sorts;
- `std/collections`: only what a pilot needs (no speculative Set/Deque);
- `std/assert`.

Pilots:

1. `sortfield` — C9;
2. `template` — C8 (callbacks/handlers) where possible;
3. `db` — C1/C2/C3;
4. `http/framework` — C8 + C3;
5. `text`/`cli`/`fs` — C7/C10.

Metrics per pilot:

- LOC before/after (code only);
- tests before/after;
- compile time and runtime delta;
- number of workarounds removed.

**Exit:** at least two pilots reduce ≥20% LOC with no >5% runtime regression;
otherwise stop and keep the workaround.

## 7. M5 — Migrate the remaining glue libraries

Order:

1. `text`, `cli`, `fs`;
2. `template`, `i18n`, `scan` (scan only if C3/C4 suffice; otherwise keep);
3. `json`, `db`;
4. `http/framework`;
5. `task`/`channel` only if C8 covers the pool shape;
6. consumer `sortfield`, `dbmesh`.

Rules:

- one package per slice; tests and catalog in the same slice;
- no API change without a migration note;
- no rewrite of `crypto`, `tls`, `x509`, `asn1`, `rsa`, `ecdsa`, `ed25519`,
  `bignum`, `net` protocol code;
- a package that does not improve is left as-is; "migrated" is not a goal.

**Exit:** the list of migrated packages and their LOC deltas is in
`seed-libs/COMPOSITION_MIGRATION.md`; `make libs` is green on Linux/macOS and
the recorded Windows matrix.

## 8. M6 — Generics (conditional)

Trigger only if all are true:

1. C1-C9 are merged and stable;
2. at least two library consumers still duplicate a generic shape in a way
   `sort_by` + nested containers + lvalues cannot remove;
3. a prototype shows >20% LOC reduction in those consumers;
4. the concept budget allows one more form and the compiler growth is
   acceptable.

Scope if triggered:

- `fn f[T](...)`, `struct S[T]`, `enum E[T]`;
- monomorphization only; no traits, bounds, type erasure, dynamic dispatch;
- nested type arguments;
- explicit instantiation and inference rules;
- compile-time and binary-size gates.

Otherwise, close M6 as "not needed" and keep the concrete library shapes.

## 9. M7 — Deferred/rejected review

Review the deferred list in `COMPOSITION_SPEC.md` §14 with the M4/M5 data:

- methods: only if a corpus shows the 30% LOC threshold;
- expression if/match/tuples: only with a consumer and a dedicated type-system
  slice;
- `for ref`: only if `List[Node]` copies are a measured cost;
- closures with capture/traits/views: rejected for this track; reopen only with
  a new design and a new budget.

## 10. Worktree and commit policy

- Branch `feat/composition-foundations` in `seed-lang` and `seed-libs`, based on
  `github/main`.
- The original checkouts are not modified. The worktree directories are
  `C:\dev\seed-composition\lang` and `C:\dev\seed-composition\libs`.
- One feature per commit; no "refactor + feature" commits.
- Every commit updates the spec/docs and the grammar/surface/budget when the
  language surface changes.
- No build artifacts, caches, binaries or generated files enter the index.
- Merge only after the milestone gate; tag the milestone in the worktree branch
  if useful for review (`composition-m1`, `composition-m2`, ...).

## 11. Risk register

| Risk | Mitigation |
|---|---|
| C1 `bytes` copy aliases mutable data | Keep current copy semantics; add independence tests; COW separately |
| C2 nested drop leaks/double-frees | Recursive drop with `mem_live` baseline; negative tests |
| C3 lvalue/borrow breaks alias rules | Conservative same-root refusal; ref cannot escape; differential tests |
| C4 multi-word copies are expensive | Document cost; provide index+ref path; no hidden copies |
| C7 namespaces break consumers | Compatibility window; strict gate only after migration |
| C8 function pointers break ABI/checker | Non-capturing only; no `ref`/resource/task in type; ABI gate |
| C9 sort unstable/performance | Stable algorithm; random differential; benchmark gate |
| Compiler growth without consumer win | M0 corpus + M4 pilot gate; revert if <20% |
| SDK/LLM-generated tests pass by accident | Negative controls, mutation tests, differential seed0/seedc |

## 12. Definition of done

The composition track is done when:

- C1-C10 are implemented or explicitly rejected with a decision record;
- every feature has positive/negative tests and a doc update;
- `seedc` self-hosts and `make gates` is green;
- at least two real libraries and one consumer have measured LOC reductions;
- `seed-libs` has a migration record and no rewritten protocol/algorithm
  package;
- the concept budget is still within the reviewed limits;
- the original checkouts remain untouched and the branch can be reviewed or
  dropped without affecting the release.
