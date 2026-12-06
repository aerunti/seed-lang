# seed-lang rebuild roadmap

**Status:** clean-history reconstruction of the Seed language repository, with
the rewrite naming applied from the first commit.

**Source of truth:** `C:\dev\seed\lang` at
`d43735b55474cc4196f821aa0561220eb2ecc5ac`
(tree `a2de3eea4b5242939c0fddd455839e398de72483`, 1,668 tracked files).

**Target:** `C:\dev\seed\seed-lang`, a new repository with a new `.git` history.
The rewrite name `seed-lang` and the sibling name `seed-libs` are used
consistently; the old workspace names do not survive into the reimplementation.

## Naming migration

Every stage applies the same mechanical rename to the source tree. No logic,
API or test-behaviour change is allowed in this migration.

| Source (workspace) | Reimplementation |
|---|---|
| `seed/lang` | `seed-lang` |
| `seed/libs` | `seed-libs` |
| `../libs` | `../seed-libs` |
| `../lang` | `../seed-lang` |

The sibling checkout used by `make libs`, `surface_audit.sh`, the Windows test
imports and the documentation is therefore `../seed-libs`. The only place that
still names the older workspace paths is the rename table above.

## Why this exists

The current history records how the tree was developed, including corrections,
reverts and experiments. The rebuild records the resulting architecture and its
final naming as a short sequence of reviewable stages. A reader can understand
the project in ten commits instead of replaying the archaeology.

## Invariants

- The final file set equals the source-of-truth file set plus
  `tests/lib/prebuilt.sh`, the requirements/build guide and this roadmap.
- Every source file equals the source-of-truth file after the naming migration
  above. No unrelated edits are allowed.
- Only source, tests, documentation and scripts are committed. Build artifacts
  are ignored and never committed (artifact policy below).
- One stage is one commit and one annotated tag.
- If a stage fails acceptance, amend the stage (or rebase the stage range)
  before tagging it. Never add a `fix:` commit to repair an earlier stage.
- Commit messages describe the resulting capability, not the debugging path.
- Tags are local reconstruction checkpoints. `v0.1.0-alpha` is the code
  release; `v0.1.1-alpha` is the documentation release.
- The repository starts with no remote. GitHub and the evolua bares are out of
  scope for this rebuild.

## Stages

| Stage | Tag | Commit | Adds | Acceptance |
|---|---|---|---|---|
| 0 | `v0.0.1-scaffold` | `chore: establish the seed-lang repository` | `.gitattributes`, `.gitignore`, `LICENSE`, `README.md`, `VERSION`, `REBUILD_ROADMAP.md` | The index contains exactly these files; the naming grep is empty outside this roadmap; no artifact path is tracked. |
| 1 | `v0.0.2-bootstrap` | `feat(bootstrap): add the C11 stage-0 interpreter` | `bootstrap/` | `make -C bootstrap seed0` succeeds on Linux; no object file or binary is tracked. |
| 2 | `v0.0.3-compiler` | `feat(compiler): implement the Seed compiler` | `compiler/`, `tools/seedbuild.sh`, `tools/seed_compile.sh`, `tools/seed_install.sh`, `tools/seed_project.sh`, `tools/seeddeps.sh`, `tools/seed_units.sh` | `bash tools/seedbuild.sh build compiler/seedc.sd --out /tmp/seedc --cache /tmp/seedcache` succeeds; `seedc --check` accepts the small fixture compiled for the stage. |
| 3 | `v0.0.4-tooling` | `feat(tooling): add the developer helpers` | `tools/beginner_session.sh`, `tools/llm_baseline.sh`, `tools/native_compiler.sh`, `tools/seed_stage1.sh`, `tools/surface_coverage.sh`, `tools/win64_dis.py` | `bash -n` accepts every shell script; `python3 -m py_compile tools/win64_dis.py` succeeds. |
| 4 | `v0.0.5-tests` | `test(language): add the conformance corpus and gates` | `tests/`, `spec/`, `experiments/` | `bash tests/seedbuild.sh` and a representative native test run pass with the stage-2 toolchain. Library-dependent tests require the sibling `../seed-libs`. |
| 5 | `v0.0.6-docs` | `docs: add the language reference, guides and gate tooling` | `docs/`, `std/README.md`, `ROADMAP.md`, `Makefile`, `tools/concept_budget.sh`, `tools/doc_consistency.sh`, `tools/surface_audit.sh` | `make docs budget surface-audit` succeeds. With `../seed-libs` present, `surface_audit.sh --strict` is the library-consumer check. |
| 6 | `v0.0.7-examples` | `examples: add the language examples` | `examples/` | `seedc examples/01_hello.sd /tmp/hello && /tmp/hello` prints the recorded output; a representative set of examples builds. |
| 7 | `v0.1.0-alpha` | `release: record the alpha reconstruction` | this roadmap's execution record | The file set matches the source plus this roadmap; the naming grep is empty outside this file; the artifact check is empty; tag list and commit count are recorded. |
| 8 | `v0.1.1-alpha` | `docs: add requirements and per-platform build guide` | `REQUIREMENTS.md`, `BUILDING.md`, `README.md`, `REBUILD_ROADMAP.md` | The requirements and platform matrix are accurate; Linux, Windows and macOS status are explicit; the measured build/test times are recorded; naming and artifact checks still pass. |
| 9 | `v0.1.2-alpha` | `build: split gate tiers and reuse the toolchain` | `tests/lib/prebuilt.sh`, gate-tier Makefile targets, per-user install cache, `SEED0`/`SEEDC`/`SEEDC_SELF`/`SEEDC_NATIVE` test contract | `gates-smoke` and `gates-fast` pass; `gates-broad` completes; `gates-full` keeps the cold chain, compiler, self-host and seedbuild; no artifact or naming regression. |

## Artifact policy

The `.gitignore` is source and is committed in stage 0. The following paths and
patterns are build or package outputs and must never enter the index:

```
build/            .build/          .seed-cache/      .qoder/
bin/              target/          dist/
*.o  *.a  *.so  *.elf  *.exe  *.dll  *.pdb  *.ilk  *.obj  *.lib  *.exp
*.tmp  *.log  tmp_*  /timing  /scratch/  /p2.sd  /p3.sd
bootstrap/seed0  bootstrap/seed0.exe
```

Verification:

```sh
git ls-files | grep -E '^(build|\.build|\.seed-cache|\.qoder|bin|target|dist)/'
# must print nothing
```

## Final verification

Run while the source branch is still available as `main` in the reconstruction
clone, and after every stage:

```sh
# No old workspace name survives outside this roadmap.
git grep -nE 'seed/(lang|libs)|\.\./(libs|lang)' -- . ':(exclude)REBUILD_ROADMAP.md'
# must print nothing

# The file set is the source file set plus tests/lib/prebuilt.sh, the
# requirements/build guide and this roadmap.
git ls-files | grep -E '^(build|\.build|\.seed-cache|\.qoder|bin|target|dist)/'
git rev-list --count HEAD   # 10

# Every source path exists with the migrated content; the extra paths are
# tests/lib/prebuilt.sh, REQUIREMENTS.md, BUILDING.md and REBUILD_ROADMAP.md.
```

After the final tag, delete the source branch and remotes, expire the reflog and
run `git gc --prune=now` so the new `.git` contains only this history.

## Execution record (2026-11-29)

- Source of truth: `d43735b55474cc4196f821aa0561220eb2ecc5ac`
  (tree `a2de3eea4b5242939c0fddd455839e398de72483`, 1,668 tracked files).
- Reconstruction: 10 commits, one per stage.
- Tags: `v0.0.1-scaffold`, `v0.0.2-bootstrap`, `v0.0.3-compiler`,
  `v0.0.4-tooling`, `v0.0.5-tests`, `v0.0.6-docs`, `v0.0.7-examples`,
  `v0.1.0-alpha`, `v0.1.1-alpha`, `v0.1.2-alpha`.
- Final index: 1,672 tracked files (the source file set plus
  `tests/lib/prebuilt.sh`, the requirements/build guide and this roadmap).
- Naming: the migration table was applied to every stage. The check
  `git grep -nE 'seed/(lang|libs)|\.\./(libs|lang)' -- . ':(exclude)REBUILD_ROADMAP.md'`
  is empty.
- Artifact check: empty. No `build/`, `.build/`, `.seed-cache/`, `.qoder/`,
  `bin/`, `target/` or `dist/` path is tracked.
- Measurements: Linux `seed0` 1.08 s and `seedc` 57.25 s; cold `test-native`
  293/293 in 55.30 s; `gates-fast` (warm toolchain) 293/293 in 113 s;
  `gates-broad` complete in 796 s (~13.3 min), including mutation, truncation,
  fuzz, tasks, network/IO and packaging. `gates-full` was not run. Windows
  `seedc` self-host 99.12 s. The reconstruction session recorded 113/119 ok
  with a temporary `../seed-libs` junction and 5 environment/tooling breaks;
  the current PowerShell gate records 125 cases, 124 ok, 1 expected refusal,
  0 gaps, 0 breaks and 0 skips. Details in `BUILDING.md` and
  `docs/WINDOWS_PORT.md`.
- History: the old commits, tags and remotes were removed; after
  `git gc --prune=now` the repository keeps only this ten-commit history.

## Non-goals

- Replaying bug-fix, revert or failed-experiment commits from the old history.
- Any logic, API or test-behaviour change beyond the naming migration and the
  requirements/build documentation.
- Publishing this repository to GitHub or to an evolua bare during the rebuild.
- Implementing `seed-libs` in this repository.
