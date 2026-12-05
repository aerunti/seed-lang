# seed-lang pre-alpha / alpha release roadmap

Status: active gate set · Baseline: `0.1.5-alpha` · Scope: product release
readiness, not new language features.

The old pre-alpha plan assumed an LLVM toolchain, a package registry, `.sdi`
interfaces and a hosted service. The current variant ships a self-hosted
compiler, a static site, GitHub Releases and local path dependencies. This
version keeps the product question — *can a small external cohort build real
projects without heroics?* — and drops the assumptions that no longer exist.

## Objective

Make the alpha usable and supportable by people who did not build the compiler:

- a fresh install works from the published instructions;
- a real project can use the starter libraries;
- failures are diagnosable without repository knowledge;
- the release contract is explicit about what is stable and what is not;
- the team can triage the result with bounded effort.

Success is measured by observed users, not by feature count.

## Gate PA0 — Freeze the alpha contract

Deliverables:

- A release snapshot: `VERSION`, `CHANGELOG.md`, the language reference, the
  spec files and the tag/commit recorded together.
- A compatibility statement: what is source-stable in the alpha, what may
  change, and the deprecation policy.
- A defect triage contract: P0 (data loss, crash in safe code, unsafe escape),
  P1 (release blocker), P2/P3 with response expectations.
- A rollback procedure for the release and the site.
- The target matrix with support levels copied from
  [`../docs/PLATFORMS.md`](../docs/PLATFORMS.md).

**Exit:** the snapshot and policy are published; the rollback has been
exercised once.

## Gate PA1 — Starter set and installed workflow

The starter set is `text`, `cli` and `fs`, with `sortfield` as the installed
consumer. `scan` remains specialised; `json` stays experimental.

- Every starter package has a version, a documented API, focused tests and a
  platform statement.
- `seed new`, `check`, `build`, `run`, `test` and `pkg resolve/install/verify`
  work from a clean prefix on Linux.
- Windows and macOS package support is stated explicitly, including refusals.
- A `kind = "lib"` project publishes a versioned shared library and the
  consumer links it.

**Exit:** `make libs` and `make install-check` pass; a cold `seed new` project
using all three starter packages builds, tests and runs.

## Gate PA2 — Onboarding path

- One getting-started path: install → `seed new` → edit → `seed run` →
  `seed test` → add a local dependency.
- The path works on a clean Linux machine and a clean Windows machine with
  PowerShell 7.
- The Windows path needs no C compiler when a release artifact is used.
- The site, README, `docs/START_HERE.md`, `docs/TOOLS.md` and
  `docs/WINDOWS.md` agree on commands, output paths and version.
- A smoke checklist verifies compiler, shell, dependency store and target.

**Exit:** at least one person outside the project completes the path
unassisted, with timestamps and every blocker recorded.

## Gate PA3 — Diagnostics quality

- Rank the twenty most common first-week failures from the onboarding and
  corpus (move-after-use, missing `?`, wrong result payload, resource move,
  unsafe boundary, task capture, file/network error handling, manifest and
  lock errors, target-mode mistakes).
- For each: reproduce, show the current message, name the invalid operation,
  suggest the repair where one exists and link the exact document section.
- Line/column diagnostics remain accurate; a missing case is a test.

**Exit:** every top-20 item either names the problem and repair or carries an
explicit deferral; reproducing programs are regression fixtures.

## Gate PA4 — Release and site consistency

- GitHub Release, `release.json`, `SHA256SUMS`, the site downloads and
  `seed --version` agree.
- Every sample on the site and in the docs compiles with the tagged release.
- No page claims a platform, library or feature that the gates do not cover.
- The release page states signing state, known limitations and the support
  matrix.
- Old URLs redirect; links are checked; the docs are generated from canonical
  Markdown.

**Exit:** a link/claims check runs in CI; a fresh download from the site
compiles and runs hello plus the starter-library consumer.

## Gate PA5 — Migration notes

Publish short pages for Rust, C, Zig and Go developers:

- ownership and cleanup mapping;
- error handling with `Result`/`Option`;
- concurrency with `spawn` and `parallel for`;
- `unsafe` and FFI;
- five runnable before/after snippets per page;
- differences stated as differences, not as missing features.

**Exit:** every snippet compiles with the release; claims link to the language
reference.

## Gate PA6 — Performance and regression baseline

- Record the official benchmark set with host, compiler version, target and
  raw data.
- Add a regression job that re-runs the set for release candidates and blocks
  on a confirmed regression beyond the documented tolerance.
- Do not optimize for rank; optimize for a user-visible gap.

**Exit:** two consecutive release candidates pass the same gate unmodified;
the page matches the recorded data.

## Gate PA7 — Legal, provenance and security

- License audit of the compiler, `seed-libs` starter set and release assets.
- Build provenance: toolchain versions, commit, artifact hashes and the
  procedure to rebuild.
- Security policy, private reporting and supported-version statement.
- No secrets in the repository or release pipeline.

**Exit:** the audit lists every component with outcome; the artifact can be
rebuilt from the recorded inputs; no open P0/P1 security finding remains.

## Gate PA8 — Cohort run

Run the alpha with a small invited cohort.

- Provide the install path, the getting-started and a support channel.
- Collect only the data needed to triage: command outcomes and failure text,
  never source content.
- Measure: install success, first build, first test, first dependency, first
  shared library and first bug report.
- Close at least one full feedback loop from report to release note.

**Exit:** defined thresholds are met or the responsible gate is reopened; the
result and limitations are published.

## Non-goals

- New language surface (use `roadmap-surface-v2.md`).
- A package registry, workspace or semver solver.
- General platform expansion (use the target roadmaps).
- GUI, games, mobile or AI tracks as release blockers.
- A 1.0 date or a stability promise the alpha cannot keep.

## Risks

| Risk | Response |
|---|---|
| Documentation drifts from the release | One generated source, link/claim checks, version in CI |
| Windows path needs an undocumented tool | Release artifact ships the toolchain; clean-VM check |
| Library consumption is confusing | Keep the vendoring/local-path recipe; do not promise a registry |
| Diagnostics require compiler internals | PA3 owns user-facing repair text |
| Product tracks consume core capacity | They stay demand-driven under `roadmap-core.md` |
