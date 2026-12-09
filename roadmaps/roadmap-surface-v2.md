# Seed surface evolution (post-v2)

Status: active proposal track · Baseline: `0.1.5-alpha` surface and
`spec/surface.txt` · Supersedes the old `roadmap-surface-v2.md` migration.

The old surface-v2 track (SV0–SV9: `return`, `enum`, `else if`, dotless struct
literals, `Some`/`None`/`Ok`/`Err`, newline termination, literal inference and
the AST codemod) is **already the current language**. Re-running that migration
would be a regression. This roadmap owns only changes made after that surface.

## Current contract

| Kind | Count / form |
|---|---|
| Keywords | 23 (`break`, `const`, `continue`, `else`, `enum`, `false`, `fn`, `for`, `if`, `import`, `in`, `let`, `match`, `parallel`, `pub`, `ref`, `return`, `spawn`, `struct`, `true`, `unsafe`, `while`, `resource`) |
| Types | 12 (`bool`, `bytes`, `f32`, `f64`, `file`, `i32`, `int`, `rune`, `string`, `u32`, `u64`, `u8`) |
| Safe builtins | 25 |
| Unsafe builtins | 7 (`bytes_ptr`, `file_fd`, `peek64`, `peek8`, `poke64`, `poke8`, `syscall`) |
| Diagnostic builtins | `mem_live`, `mem_peak` |
| Target ABI | 43 names in `spec/target-abi.txt`, counted separately |

The language has no traits, inheritance, GC, general borrow
checker or async/await. Generics are monomorphized and closures capture by
value without escaping (§4.1 of LANGUAGE.md). `ref` borrows for one call. Resources move; copyable
values copy; scope exit cleans up.

## Why a new track

The compiler still accepts target names globally, imports flatten source, and
the module/import-path resolver is not the final shape. Those are language-
adjacent changes that need the same evidence discipline as new syntax. This
track exists so they do not arrive as unreviewed one-off patches.

## Proposal rule

A proposal enters this roadmap only with:

1. a real consumer in `seed-lang`, `seed-libs` or a documented reference
   project;
2. the concept cost: which name or rule is added, removed or changed;
3. the compatibility impact and a migration/refusal plan;
4. the evidence plan: positive, negative, mutation control and output golden;
5. an owner and a target gate.

Ideas without a consumer stay in the issue tracker, not here.

## Gates

### S0 — Freeze the current surface

- `spec/surface.txt`, `spec/budget.json`, `docs/LANGUAGE.md` and the checker
  agree.
- The surface audit reports no name that is accepted but unused by any library
  or test (`make surface-audit --strict` when the sibling is present).
- Target ABI names are not counted as language and each has a portable
  fallback or an explicit target refusal.
- Old v1 aliases (`ret`, `elif`, `type`) are gone; no compatibility flag
  returns.

**Exit:** `make docs`, `make budget` and `make surface-audit` pass.

### S1 — Module/import identity

Replace the remaining global-name and flattening assumptions with one reviewed
import model.

- One resolver decides `import` paths, target modules (`std.isa`, `std.os`,
  `std.bare`) and project dependencies.
- Duplicate or ambiguous symbols are refused, not silently resolved.
- `pub` visibility is enforced at the module boundary.
- Installed projects resolve the same way as in-tree builds.
- Target names can only be reached through the module that owns them; the
  global fallback is removed in the same slice as the last consumer.

**Exit:** a program cannot call a target name without the import; in-tree,
installed and dependency builds agree; a negative test proves the refusal.

### S2 — Ownership and view rules

- Document and test the view-origin contract: a view is a window into the
  caller's buffer, valid for the call.
- Reject storing or returning a `ref`; reject a view whose owner is released
  inside the statement.
- Close aggregate, nested-resource and task-boundary gaps with negative
  fixtures.
- Keep `unsafe` as the only raw-memory/FFI boundary.

**Exit:** the memory/safety gates and the relevant `intersections`,
`runtime-limits` and task cases pass; new refusals have mutation controls.

### S3 — Task surface

- Keep `spawn`, `parallel for`, scoped marks, `task_join_any` and join-last as
  the whole concurrency surface.
- Reject shared mutable task state at check time.
- Make task failure and cancellation semantics explicit; no hidden async.
- `try_spawn`/recoverable startup enter only with a consumer and a measured
  need; otherwise stay out.

**Exit:** task tests, parked/wait-cost measurements and failure-path controls
pass.

### S4 — Literal, numeric and formatting rules

- One documented rule for integer/float literal inference and conversion.
- Checked arithmetic and overflow behavior stated per operator.
- Formatting (`print`, `f64` output) is stable and tested.
- No implicit allocation or hidden runtime initialization.

**Exit:** codegen and formatting goldens cover the rule; docs match.

### S5 — Diagnostics and tooling contract

- Every refusal has a stable code or a stable first line, a span and a repair
  hint where one exists.
- Machine-readable diagnostics are a documented format, separate from prose.
- The formatter/parser round-trip is idempotent for accepted source.
- A deprecated form refuses with a migration message, not an unrelated parse
  error.

**Exit:** diagnostics tests and the parser/fuzz gates pass; the published
contract is versioned.

## Migration discipline

- One change per gate; no drive-by renames.
- Codemods are AST-driven or parser-verified, never regex-only on identifiers.
- A surface edit updates `spec/`, `docs/LANGUAGE.md`, the checker, the tests
  and the changelog in the same change.
- Re-anchoring an output golden is a reviewed promise about byte layout, not a
  way to make a test pass.

## Non-goals

- Repeating the v1→v2 migration.
- Adding traits, generics, closures, inheritance, a GC or a general borrow
  checker.
- Adding names to avoid a library design decision.
- A second grammar path maintained indefinitely.

## Risks

| Risk | Mitigation |
|---|---|
| Surface grows by convenience | Consumer + budget gate; `make budget` |
| Target names become a second language | `spec/target-abi.txt`, module ownership, `surface-audit --strict` |
| Codemod breaks valid code | AST-driven change, idempotence and compile-after-migrate gates |
| Docs lag the checker | `make docs` in the same change |
| Two syntaxes linger | Remove the old form in the cutover gate |
