# AGENTS.md

This is the entry point for AI agents and LLMs working on this project.
Read it before changing code.

## 1. Language and libraries

This project is written in **Seed**.

- Seed language and compiler: <https://github.com/aerunti/seed-lang>
  - `docs/LANGUAGE.md` is the language contract.
  - `docs/TESTING.md` explains project tests, case tests and TAP output.
  - `BUILDING.md` explains the toolchain.
- Seed libraries: <https://github.com/aerunti/seed-libs>
  - `catalog.json` lists the packages; each package has `src/` and `tests/`.
- If the sibling checkouts exist, read them directly: `../seed-lang/docs/`
  and `../seed-libs/`. Declare dependencies in `seed.toml`, then run
  `seed pkg resolve` and `seed pkg install` before using them.

## 2. Project documents

Keep these current; they are part of the deliverable, not optional notes.

- `README.md` — what the project is, quickstart, layout.
- `docs/PRD.md` — product requirements: problem, users, goals, metrics.
- `docs/SPECS.md` — technical specification: architecture, interfaces, errors.
- `docs/ROADMAP.md` — now / next / later and version targets.
- `docs/CHANGELOG.md` — user-visible changes, Keep a Changelog style.
- `docs/DECISIONS.md` — architecture decision records (append-only).
- `docs/DOCS.md` — code documentation standard and `seed doc` usage.
- `docs/RELEASE.md` — the pre-tag checklist.

## 3. Before every commit

1. Add or update **unit tests** and **e2e tests** for the change.
2. Run `seed check`, `seed build` and `seed test`; run the e2e suite. All
   must pass. Do not commit red tests.
3. Update the documentation affected by the change: README, SPECS, PRD,
   ROADMAP, CHANGELOG, DECISIONS and this file when the workflow changes.
   Run `seed doc --check` after changing code docs or guides.
4. Keep `seed.lock` in the commit. Never commit build artifacts, caches,
   generated binaries, secrets or local scratch files.
5. One logical change per commit, with the *why* in the message.

## 4. Tags and releases

Never create a tag unless all of these are true:

- the tree is clean and `seed test` plus the e2e suite are green;
- `seed doc --check --strict` passes;
- `docs/CHANGELOG.md` has a dated section for the version;
- the version in `seed.toml` matches the tag;
- README, SPECS, PRD, ROADMAP and AGENTS are current;
- `docs/RELEASE.md` is complete;
- security, compatibility and migration notes are handled.

Tag a reviewed commit, never a dirty tree. Prefer a signed tag.

## 5. PRD rule

If `docs/PRD.md` is still a stub, ask the user for the product goals, users,
constraints and success metrics. If the user asks you to proceed, generate a
draft from the project structure, mark it `DRAFT - needs review`, and list the
open questions. Never present guesses as facts.

## 6. Style

- Small, direct functions; comments explain why, not what.
- Errors are explicit (`Result`/`Option`); resources are scope-owned.
- Tests are deterministic: no network, no clock, no ordering assumptions.
