# Slogan shortlist

Positioning options for Seed, grounded in the benchmark record. This is a menu,
not a decision: pick one primary and optionally one backup, and record the pick
through the choosing process below.

## What the slogans may claim

Sources: [`docs/BENCHMARKS.md`](docs/BENCHMARKS.md) (2026-12-16 record, core
tier, 3 workloads, one host), [`spec/budget.json`](spec/budget.json) and
[`README.md`](README.md).

- **Surface:** 23 keywords, 12 type names, 29 safe builtins (plus 7 unsafe and 2
  diagnostic), checked by `make docs`.
- **Model:** deterministic scope cleanup, no GC, no manual `free`; `ref`
  borrows only for a call; raw memory and FFI require `unsafe`.
- **Build:** 6–9 ms per benchmark program (C `-O2`: 47–59 ms).
- **Artifact:** 18–26 KB static native binaries that link nothing (C `-O2`:
  ~20 KB; Rust ~4.5 MB; Go ~2.4 MB; Zig ~1.9–2.1 MB).
- **Execution:** geometric mean 1.30× C `-O2` wall time on the core tier; ahead
  of C `-O0` (1.47×); comparable to Go (1.22×) and Zig (0.96×).
- **Memory:** peak RSS 19–32 MiB, below Go (25–42 MiB) and above C, Rust and
  Zig on the same rows.

Do not claim "faster than C", "lowest memory" or "zero overhead": the current
record does not support them. The project is an alpha, and the numbers above are
three core-tier workloads on one host.

## Candidates

1. **Few concepts. Few kilobytes. Few wasted cycles.**
   Ties the 23-keyword surface, the 18–26 KB binary and near-C execution
   together.

2. **23 keywords. 18 KB binary. Near-C speed.**
   The most concrete line; works as a hero tagline.

3. **Smaller than C. Lighter than Go. No GC at all.**
   Direct comparison: binary under C `-O2`, RSS below Go, no collector.

4. **Compiles in milliseconds. Ships in kilobytes. Runs near C.**
   Leads with the least obvious advantage (6–9 ms builds) plus size and speed.

5. **No runtime. No GC. No megabytes.**
   Short, rhythmic, positioned against managed runtimes.

6. **An 18 KB native binary small enough for L1 cache.**
   Memorable and technical; 18–26 KB fits a typical 32 KB L1d.

7. **Small to learn. Faster to build. Cheaper to run.**
   Aimed at adopters: small surface, near-instant builds, predictable cost.

8. **Memory you can reason about, not memory a collector frees.**
   States deterministic ownership without promising the lowest absolute RSS.

9. **Designed by subtraction: fewer keywords, fewer bytes, fewer wasted cycles.**
   Turns the concept-budget rule into positioning.

10. **Lean from source to binary: tiny grammar, tiny artifacts, C-class output.**
    Covers the whole chain (language → binary → execution) without a vague
    future promise.

## How to choose

- Vote by number on the slogan issue/discussion: `2` for a single favorite,
  `2+6` for a primary plus backup.
- If there is no thread yet, open an issue titled "Slogan shortlist" or comment
  where this file is shared.
- Numbers are fixed. New candidates take the next free number and must respect
  the evidence section.
- When a pick is made, add a short line here with the date and where the slogan
  is used (README, site, release notes).

## Considered, not shortlisted

`"Back to basics, build for the future"` — "basics" reads nostalgic against
generics, closures and shared libraries; "future" overpromises for an alpha;
and the second half is ungrammatical ("build for future" → "built for the
future").
