# Composition spec (draft)

**Status:** draft for implementation, not a released contract.
**Base:** `seed-lang` at `e2eaca9f` (after `v0.1.5-alpha`), `seed-libs` at
`c86933d`.
**Branch/worktree:** `feat/composition-foundations` in
`C:\dev\seed-composition\lang` and `C:\dev\seed-composition\libs`.

This document specifies the minimum composition layers that remove structural
workarounds from the compiler, the libraries and their consumers. It is
deliberately narrower than "add generics, closures and traits". The rule is the
project rule: a new concept must remove more than it adds.

The sequence and gates are in [COMPOSITION_ROADMAP.md](COMPOSITION_ROADMAP.md).
The library migration plan is in
`../seed-libs/COMPOSITION_MIGRATION.md`.

## 1. Why

The current tree documents the same walls in several places:

- `seed-libs/db/src/db.sd` cannot store `bytes` in a struct and cannot use
  `List[List[DbValue]]`;
- `seed-libs/template/src/template.sd`, `task/src/task.sd`,
  `http/src/framework.sd` and `i18n/src/i18n.sd` say the library cannot own the
  behavior because the language has no function values;
- `seed-libs/io/src/io_macos.sd` is a copy of the `io.sd` API because there is
  no target-aware import;
- `seed-libs/scan/src/scan.sd` is a manual scanner because a slice of a borrowed
  buffer cannot be stored or iterated;
- the compiler itself uses index loops and `get(ref nodes, i)` because
  `List[Node]` cannot be iterated and an element cannot be borrowed.

These are not domain algorithms. They are composition gaps: the tree can
implement a protocol, but it cannot express the reusable shape around it. This
spec closes the gaps that pay for themselves in the existing corpus. It does not
promise a general-purpose type system.

## 2. Design constraints

Every feature in this spec MUST preserve:

- no GC and no manual `free` in safe code;
- resources move and the scope destroys; values copy;
- `ref` remains a borrow that does not escape (the only extension is a
  call-scoped borrow of a container element, defined in C3);
- no exceptions, no unwinding, no async runtime;
- no capturing closures, no traits/interfaces, no inheritance;
- no operator overloading;
- the concept budget in `spec/budget.json` and `docs/LANGUAGE.md` §10.

If a feature cannot be described with these rules, it is out of scope even if it
would shorten a library.

## 3. Feature catalogue

| ID | Feature | New keyword? | New type form? | New builtin? |
|---|---|---|---|---|
| C1 | `bytes` in struct fields | no | no | no |
| C2 | Nested containers (`List[List[T]]`, `Map[K, List[T]]`) | no | no | no |
| C3 | `List`/`Map` indexing and element lvalues | no | no | no |
| C4 | Multi-word iteration and `Map` pairs | no | no | no |
| C5 | `main` exit/result forms | no | no | no |
| C6 | Runtime gaps: `str(f64)`, `read`, `assert`, `const` | no | no | `read` only, if accepted |
| C7 | Target imports and qualified namespaces | contextual `as` | no | no |
| C8 | Non-capturing function references | no | yes (`fn(T)->R`) | no |
| C9 | `sort_by` intrinsic | no | no | no (std intrinsic) |
| C10 | Assignment operators (`+=`, `++`) | no | no | no |
| C11 | Deferred/rejected | — | — | — |

The recommended budget for C1-C10 is **+0 reserved keywords, +1 type form,
+0 or +1 builtin**. `as` is contextual inside `import`; it is not counted as a
reserved keyword. `sort_by` is a compiler-known std intrinsic, not a language
surface name.

## 4. C1 — `bytes` in struct fields

### Syntax

No new syntax. A field of type `bytes` is accepted in a `struct` and in a
`resource`.

```sd
struct Blob {
  kind: int;
  data: bytes;
}
```

### Semantics

- `bytes` is a copyable value (as it already is at top level).
- A struct is copyable if every field is copyable. A struct with `bytes` is
  therefore copyable, and its copy follows the current `bytes` copy rule.
- A struct/resource with `bytes` drops the byte payload at scope exit, return,
  break and match-arm exit, like a local `bytes`.
- `bytes` inside `List[T]`, `Map[K,V]`, arrays and nested structs is allowed if
  the containing type is copyable.
- A `resource` may contain `bytes`; the resource still owns its `file` fields
  and destroys both in declaration order.

### Explicitly not decided here

The current docs say the prototype copies deeply and COW is R5.5. This spec
does not change that. The implementation MUST follow the existing `bytes`
copy semantics; a later COW change must preserve observable independence.

### Consumers

- `db`: a blob is `bytes`, not a hex `string`;
- `json`: string spans and decoded values can own bytes directly;
- any parser with a binary token.

### Diagnostics

- using a moved resource field after a move is the existing move error;
- `print` of a struct containing bytes remains the aggregate debug path, not a
  new format.

### Tests

- positive: construct, copy, mutate one copy, drop in scope, return from a
  function, store in `List`, `Map` value, nested struct;
- negative: use after move of a `resource` field; resource in a plain struct is
  unchanged;
- memory: `mem_live` returns to baseline after a scope with bytes fields.

## 5. C2 — Nested containers

### Syntax

The existing type syntax is extended recursively:

```sd
let rows = List[List[int]]();
let by_name = Map[string, List[string]]();
```

### Semantics

- `List[T]` and `Map[K,V]` remain intrinsic, monomorphized types.
- A container is copyable if its element/value type is copyable. Nested lists
  are copyable; resource elements remain resources.
- Copy and drop are recursive: a copy of `List[List[int]]` does not alias a
  mutable inner list; dropping the outer list drops every inner list.
- `Map` keys remain scalar/`string`; `bytes` is still not a key.
- `Map` values may be `bytes`, `List[T]` or a copyable struct.

### Access

Nested reads use C3 indexing or a temporary:

```sd
let row = matrix[i];
let x = row[j];
```

`matrix[i][j]` is allowed as a **read-only** expression in v1. It returns a copy
of the inner element; it cannot be assigned through (`matrix[i][j] = x` is
refused until nested write-back is specified). To mutate, bind the row and use
`row[j] = x` or the existing `set` calls.

### Consumers

- `db`: `List[List[DbValue]]` instead of flat rows;
- `json`: arrays of arrays;
- graph/AST code that needs a list of child lists.

### Tests

- positive: nested literals, push/get/set, copy, drop, `matrix[i][j]` read;
- negative: `matrix[i][j] =` with a clear message; resource nested list copy;
- memory: nested drop returns `mem_live` to baseline.

## 6. C3 — `List`/`Map` indexing and element lvalues

### Syntax

```sd
let x = l[i];        // read, copy
l[i] = x;            // write
f(ref l[i]);         // call-scoped borrow of one element
l[i].field = x;      // write through a struct element
let y = l[i].field;  // read through a struct element
let v = m[k];        // Map read
m[k] = v;            // Map write
```

`l[i]` is not a new keyword. It reuses the existing index suffix.

### Semantics

- For `List[T]` with copyable `T`:
  - `l[i]` is equivalent to `get(ref l, i)`: bounds-checked, returns a copy;
  - `l[i] = x` is equivalent to `set(ref l, i, x)`;
  - `ref l[i]` borrows the element for the duration of the call, like any
    other `ref` argument. It cannot be stored, returned, captured or passed as
    a value. The existing "two refs to the same root" rule applies
    conservatively: `f(ref l[i], ref l[j])` is refused.
  - `l[i].field = x` is a read-modify-write over the element: copy the element,
    assign the field, write it back. This is defined even when the element is a
    multi-word struct. It is not a hidden reference.
- For `List[resource]`: read and write indexing are refused; use `pop`/`push`.
- For `Map[K,V]`:
  - `m[k]` is equivalent to `get(ref m, k)`; a missing key is the existing
    defined runtime error;
  - `m[k] = v` is equivalent to `set(ref m, k, v)`;
  - `ref m[k]` is not part of v1 (the value may move on rehash/set and the
    element is not addressable in the current layout).
- Out-of-bounds `List` indexing is the existing defined runtime error.
- Evaluation order: the index/key is evaluated before the right-hand side of an
  assignment, matching existing assignment order.

### Why this is the highest-value change

It removes the `let n = get(...); n.field = ...; set(...)` triple, makes
`List[Node]` and nested containers usable, and gives libraries a natural
`l[i]` spelling without adding methods. It is syntax sugar over existing
intrinsics, not a new ownership model.

### Diagnostics

- `List` index on a resource list: "List[T] holds a resource; use pop/push";
- `ref` of a temporary or a non-lvalue: existing ref diagnostic;
- `matrix[i][j] =` in v1: "nested container write-back is not supported; bind
  the row first";
- Map missing key: existing `get` error.

### Tests

- positive: read/write, struct field, ref element passed to a function,
  nested read, Map read/write, bounds error;
- negative: alias two refs to the same list root, ref escape, resource index,
  nested write;
- memory: no leak after write-back.

## 7. C4 — Multi-word iteration and `Map` pairs

### Syntax

```sd
for node in nodes { ... }       // List[Node], copies each node
for key, value in map { ... }   // insertion order, copies the value
```

### Semantics

- `for x in list` is allowed for any copyable element type, including a
  multi-word struct. The binding is a copy; mutating `x` does not mutate the
  list. The old refusal of `List[struct]` is removed.
- `for k, v in map` is allowed for `Map[K,V]` with copyable `V`. `k` is the key
  copy, `v` is the value copy, in insertion order. There is no mutation of the
  map during the loop.
- The iterable is evaluated once, as today. The loop variable is read-only.
- A `for ref x in list` form is **not** in v1. It would extend `ref` beyond a
  call; that needs a separate decision. For zero-copy traversal, use an index
  loop and `ref l[i]` from C3.
- `for` over a nested `List[List[T]]` yields a copy of each inner list; this is
  correct but may allocate. The docs MUST state the cost and recommend the
  index form for large matrices.

### Tests

- positive: List[int], List[string], List[Node], Map pairs, empty containers;
- negative: mutating the iterable, resource list, nested write;
- memory: copy count and `mem_live` baseline.

## 8. C5 — `main` exit and result forms

### Syntax

```sd
fn main() -> int { return 0; }

fn main() -> Result[void, string] {
  let f = try_open("in.txt", "r")?;
  // ...
  return Result.Ok();
}
```

### Semantics

- `fn main()` remains `void` and exits 0.
- `fn main() -> int` uses the returned integer as the process exit code.
- `fn main() -> Result[void, string]`: `Ok` exits 0; `Err(e)` prints
  `seedc: <e>` through the existing fatal-error path and exits 1.
- `fn main() -> Result[int, string]` is allowed: `Ok(n)` exits with `n`;
  `Err(e)` behaves as above.
- `?` works in `main` for the declared result type under the existing
  same-enum rule. There is no automatic error conversion between different
  `Result` instantiations.
- `return;` is allowed only in the `void` form.

### Why

`sortfield` and other CLI/service consumers currently add a `run() -> int`
wrapper solely to use `?` and return an exit code. This removes that wrapper
without adding a concept.

### Tests

- positive: Ok/Err exit codes, `?` propagation, cleanup before exit;
- negative: `main` with parameters, duplicate main, `Ok`/`Err` arity mismatch.

## 9. C6 — Runtime and constant gaps

### C6.1 `str(f64)`

- Add `str(f64) -> string` with a shortest round-trip decimal representation,
  not the display format of `print`.
- `print(f64)` keeps its documented three-decimal display; the two functions
  have different contracts.
- Handle `nan`, `inf`, `-inf`, `-0.0`, very large/small exponents.
- Refuse or define locale: the output is always `.` as the decimal separator.
- This is a runtime/compiler change, no new name.

### C6.2 `read` / `try_read`

- Add a bounded incremental file read:
  - `read(f, n) -> string`: up to `n` bytes, `""` at EOF, fatal on I/O error;
  - `try_read(f, n) -> Result[string, string]`: the recoverable form.
- `n` is `0..1 MiB`; the call blocks like the existing `read_file`.
- If the target ABI already provides an equivalent, expose it through
  `std.os` instead of growing the language budget. The implementation choice
  must be recorded in `DECISIONS.md`.
- Sockets keep `net_try_read`; this is files only.

### C6.3 `assert`

- Do **not** add a builtin. Add `std/assert.sd`:

```sd
pub fn assert(cond: bool, msg: string) {
  if !cond { die(msg); }
}
```

This is enough for tests and scripts; it adds no language name.

### C6.4 `const` strings and constant array sizes

- `const NAME = "text";` is accepted and usable where a constant string is
  expected (not as a runtime value with ownership).
- `const N = 8; let a: [N]int;` is accepted. The current literal-only array
  size is an implementation restriction, not a design decision.
- Constant expressions keep the existing integer folding; string concatenation
  of constants is out of scope.

### Tests

- `str(f64)` golden vectors including round-trip parse;
- `read` partial reads, EOF, zero, bounds, fatal/recoverable;
- `assert` pass/fail;
- `const` string and array size in positive/negative cases.

## 10. C7 — Target imports and qualified namespaces

### 10.1 Target-aware import resolution

No new source keyword. The resolver picks a target-specific module before the
portable fallback:

```text
import "io/src/io.sd"
  -> io/src/io/<target>.sd   (linux, macos, windows, bare)
  -> io/src/io.sd
```

The target name is the compiler's existing target descriptor. The library keeps
one public API; the target file implements it. The macOS gate no longer copies
`io_macos.sd` over `io.sd`.

If a package needs a manifest form, add it to `seed.toml` without changing the
language:

```toml
[target.macos]
modules = { io = "io/src/io_macos.sd" }
```

The convention above is preferred because it requires no manifest parser
change. The resolver MUST refuse an ambiguous match and MUST report the target
and paths it tried.

### 10.2 Qualified imports and namespaces

```sd
import "text/src/text.sd" as text;
import "../json/src/json.sd";

text.split_all(s, ",");
json.parse_into(ref doc, input);
```

- `as` is contextual to `import`; it is not added to the reserved keyword
  count.
- Without `as`, the alias is the imported file stem (`text`, `json`).
- Qualified access is `alias.name`; the checker resolves it in the imported
  module only.
- `pub` is enforced: a non-`pub` declaration is not visible through the alias.
  The current "accepted but not enforced" text is removed.
- Flattened unqualified names remain for one compatibility window, controlled
  by a strict-import gate; new code MUST use qualified names. The gate flips
  only after the libraries migrate.
- Duplicate unqualified names are an error once the strict gate is on.
- Re-exports (`pub import`) are out of scope for v1.

### Why

The libraries currently prefix every function (`text_`, `json_`, `db_`) and
duplicate helpers to avoid collisions. Qualified names let a library expose
`split_all` without a package prefix and let a consumer import two modules with
the same private helper name.

### Tests

- target selection for linux/macos/windows/bare; missing target fallback;
- alias resolution, collision, private symbol refusal, duplicate names;
- compatibility mode and strict mode goldens.

## 11. C8 — Non-capturing function references

### Syntax

```sd
fn less_int(a: int, b: int) -> bool { return a < b; }

let cmp: fn(int, int) -> bool = less_int;
sort_by(ref values, cmp);
sort_by(ref values, less_int);   // direct name, context infers the type
```

### Type

- `fn(T1, T2) -> R` is a type form. `fn()` is a function with no parameters;
  a missing `->` is `void`.
- Function values are one word (code address) and are copyable.
- They can be stored in `let`, struct fields and containers of copyable
  elements.
- They cannot be compared, printed, or used as `Map` keys.
- There is no function literal and no capture. Only top-level named functions
  (including `pub` functions) become values.
- v1 restricts function-type parameters and returns to copyable value types.
  `ref` parameters, `file`, `resource` and `task` are refused in a function
  type. This keeps the ABI a plain call with no lifetime.
- An `unsafe fn` cannot be a function value in v1.

### Calls

- A call through a function value uses the same argument/return ABI as a direct
  call.
- The checker reports arity/type errors at the call site.
- `spawn` still requires a named function in v1; a function value in `spawn` is
  a later decision.

### Why not closures

Capturing closures require an environment ABI, capture analysis, ownership of
captured values, interaction with `ref` and tasks, and a new lifetime story.
That is a different project. Non-capturing function references cover the
library cases that need a comparator, predicate or handler without capture.

### Tests

- positive: assign/call, pass to a function, struct field, List element,
  comparator for `sort_by`;
- negative: capture a local, `ref` parameter in the type, `unsafe fn`,
  wrong arity/type, compare/print;
- ABI: direct vs indirect call output, task interaction (function value in a
  task body if allowed by the checker).

## 12. C9 — `sort_by` intrinsic

### Syntax

```sd
sort_by(ref values, less_int);          // List[int]
sort_by(ref names, text_cmp_less);      // List[string]
sort_by(ref points, point_less_x);      // List[Point]
```

### Contract

- Signature: `sort_by(ref l: List[T], cmp: fn(T, T) -> bool)`.
- `T` is any copyable type with a known layout; resource lists are refused.
- The comparator returns `true` when the first argument sorts before the second
  (strict weak ordering, like `std::sort`).
- The sort is **stable** in v1; `sortfield` relies on stable order for equal
  keys.
- The sort is in place; it may allocate a temporary buffer proportional to the
  list length. The allocation is visible in `mem_live` until the call returns.
- It is a compiler-known std intrinsic, not a language builtin and not a new
  keyword. `std/sort.sd` documents it; the compiler lowers it or emits a call to
  a runtime helper specialized by element size.
- The implementation MUST be O(n log n) for large `n`; a small-n insertion sort
  is allowed as a cutoff.

### Why intrinsic

The user cannot declare generics. `List[T]` is already monomorphized by the
compiler, so the compiler knows the element size and can instantiate the sort
without a user generic system. This gives the library benefit (one sort) at a
fraction of the cost of generics.

### Tests

- random arrays vs a reference sort for int/string/struct;
- stability with duplicate keys;
- empty/singleton/already sorted/reverse;
- comparator that always returns false (no infinite loop);
- `mem_live` baseline after return;
- performance gate on 10k/100k elements.

## 13. C10 — Assignment operators

### Syntax

```sd
i += 1;
s += "tail";
i -= 1;
```

`++`/`--` are optional; if added, they are statements, not expressions.

### Semantics

- `+=` on `int` is arithmetic; on `string` is concatenation; on `bytes` is
  refused (bytes concatenation is already refused).
- `-=`, `*=`, `/=`, `%=` are integer-only.
- The left side must be assignable (variable, field, List element, Map value).
- The right side is evaluated before the target, matching assignment order.
- `+=` does not change line count much, but it removes token noise and aligns
  with the reference languages. It is lower priority than C1-C9.

### Tests

- all operators, target forms, evaluation order, overflow/wrap, string concat;
- negative: bytes, resource target, non-lvalue.

## 14. C11 — Deferred and rejected

### Deferred until a consumer proves the need

- **User generics** (`fn f[T]`, `struct S[T]`, `enum E[T]`): only after C1-C9
  and the library migration show that `sort_by` + nested containers + lvalues
  are insufficient. Monomorphization only; no traits/bounds.
- **Methods** (`l.push(x)`): pure sugar, no LOC reduction. Revisit only if a
  corpus measurement shows the 30% threshold in `docs/ERGONOMICS.md`.
- **Expression `if`/`match`, tuples, multiple returns**: useful, but they add
  expression/type-system surface and are not needed for the composition gaps
  above.
- **Full closures with capture**: only with an environment ABI and ownership
  design.
- **`for ref`**: an extension of `ref` beyond a call; separate decision.
- **`when target(...)` in source**: target imports (C7) are enough for the
  current libraries.

### Rejected for this track

- traits/interfaces, inheritance, dynamic dispatch;
- borrow checker, lifetimes, storable views/slices as values;
- operator overloading;
- exceptions/unwinding, async/await, GC;
- macros/comptime;
- function values with capture.

Rationale: each one either contradicts the memory model or costs more concepts
than the LOC it removes in the current corpus. The library workarounds
(concrete sorts, per-type decoders, copy-based scanners) remain the accepted
cost.

## 15. Compatibility and migration

- C1-C6 are additive; existing programs keep their meaning. `for List[struct]`
  changes a previous refusal into acceptance, not a semantic change.
- C3 changes no existing expression; `l[i]` was not valid before.
- C5 adds `main` forms; `fn main()` remains valid.
- C7 is the only breaking surface: qualified names and enforced `pub`. Ship it
  behind a compatibility window:
  1. resolver and qualified names available, unqualified still accepted;
  2. libraries migrate and the new code uses qualified names;
  3. strict gate refuses new unqualified/private uses;
  4. remove the compatibility path in a later release.
- C8 adds a type form; existing function names remain callable directly and
  become usable as values.
- C9 adds a std intrinsic; no existing name changes.
- C10 adds operators; no existing expression changes.

Every semantic change needs a `DECISIONS.md` record with the consumer and the
gate. Every syntax change needs a `grammar.ebnf`, `LANGUAGE.md`, `surface.txt`
and `budget.json` update in the same slice.

## 16. Gates

A feature is done only when all of these pass:

1. `make docs budget surface-audit` (surface/budget/grammar agreement).
2. `make test-native` and `make control-native` (positive and negative corpus).
3. `make fuzz-native` for parser/checker changes.
4. `make r8` / self-host: `seedc` still compiles itself and the fixed point is
   byte-identical where the gate requires it.
5. `make gates-fast` during development; `make gates` before merge.
6. `make libs` with the sibling `seed-libs` worktree.
7. New goldens and negative cases for every feature.
8. A LOC/metric note: before/after lines in the pilot consumer and compile
   time/runtime deltas. A feature that adds compiler surface without a measured
   consumer win is reverted.

## 17. Open questions

These need a decision record before coding the corresponding feature:

1. `bytes` copy: keep deep copy until COW, or introduce COW in the same slice?
   (Recommendation: keep current semantics; COW separately.)
2. `List` indexing: accept read/write/ref in v1, or only read? (Recommendation:
   all three; it is the main LOC win.)
3. `matrix[i][j] =`: refuse in v1? (Recommendation: refuse; bind the row.)
4. `for ref`: defer; confirm copy-only is acceptable for `List[Node]`.
5. `main` result forms: allow `Result[int,string]` or only `void`?
   (Recommendation: allow both; `int` is useful for CLIs.)
6. `read`/`try_read`: language builtin or `std.os` target ABI?
   (Recommendation: `std.os` if it can be portable; otherwise +1 builtin.)
7. `sort_by`: stable always, or stable flag? (Recommendation: stable always.)
8. `as`: contextual keyword vs default alias only. (Recommendation:
   contextual `as`; default stem alias as fallback.)
9. Function values: allow in structs/containers in v1? (Recommendation: yes,
   they are one word; no capture.)
10. Generics: trigger and scope. (Recommendation: only after C1-C9 and a
    measured failure of `sort_by` + nested containers.)

## 18. Non-goals

This spec does not try to:

- make Seed a general application language;
- match Rust's abstraction surface;
- add a package registry;
- rewrite crypto/TLS/net protocol code;
- reduce the compiler's line count at the expense of clarity;
- promise binary or source compatibility beyond the documented window.
