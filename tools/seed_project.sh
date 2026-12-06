#!/usr/bin/env bash
# Project commands behind the installed `seed` dispatcher.
set -u
set -o pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
SEEDC_BIN="${SEEDC_BIN:-$HERE/../compiler/seedc-native}"
SEEDDEPS="${SEEDDEPS:-}"
if [ -z "$SEEDDEPS" ]; then
  for candidate in "$HERE/seeddeps" "$HERE/../.build/seeddeps"; do
    if [ -x "$candidate" ]; then SEEDDEPS="$candidate"; break; fi
  done
fi
if [ -z "$SEEDDEPS" ]; then SEEDDEPS="$HERE/../.build/seeddeps"; fi
if [ ! -x "$SEEDDEPS" ]; then
  SEEDDEPS_SD=""
  for candidate in "$HERE/seeddeps.sd" "$HERE/seed/seeddeps.sd" \
      "$HERE/../tools/seed/seeddeps.sd"; do
    if [ -f "$candidate" ]; then SEEDDEPS_SD="$candidate"; break; fi
  done
  [ -n "$SEEDDEPS_SD" ] || { echo "seed: dependency source not found" >&2; exit 1; }
  target=""
  case "$(uname -s)/$(uname -m)" in
    Darwin/arm64) target="macos-arm64" ;;
  esac
  "$SEEDC_BIN" "$SEEDDEPS_SD" "$SEEDDEPS.tmp.$$" $target \
    || { echo "seed: cannot compile $SEEDDEPS_SD" >&2; exit 1; }
  chmod +x "$SEEDDEPS.tmp.$$" || { echo "seed: cannot chmod $SEEDDEPS" >&2; exit 1; }
  mv -f "$SEEDDEPS.tmp.$$" "$SEEDDEPS" || { echo "seed: cannot install $SEEDDEPS" >&2; exit 1; }
fi
UNITS_SD="${SEED_UNITS_SD:-}"
if [ -z "$UNITS_SD" ]; then
  for candidate in "$HERE/seed_units.sd" "$HERE/seed/seed_units.sd"; do
    if [ -f "$candidate" ]; then UNITS_SD="$candidate"; break; fi
  done
fi
SEED0_BIN="${SEED0_BIN:-}"
if [ -z "$SEED0_BIN" ]; then
  for candidate in "$HERE/seed0" "$HERE/../bootstrap/seed0" "$HERE/../.build/seed0"; do
    if [ -x "$candidate" ]; then SEED0_BIN="$candidate"; break; fi
  done
fi
BUILD_CACHE="${SEED_PROJECT_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/seed/projects}"
MAX_PROJECT_SOURCES=512
MAX_PROJECT_BYTES=$((32 * 1024 * 1024))

die() { printf 'seed: %s\n' "$*" >&2; exit 1; }
usage() {
  local status="${1:-2}"
  cat >&2 <<'EOF'
usage:
  seed new NAME [DIR]
  seed init [DIR]
  seed check [PROJECT]
  seed build [PROJECT]
  seed run [PROJECT] [-- ARG...]
  seed run FILE.sd [--] [ARG...]
  seed test [PROJECT] [--filter REGEX] [--format tap|plain] [--list] [--timeout N]
  seed doc [PROJECT] [--out DIR] [--check] [--strict] [--private] [--open]
  seed pkg resolve|install|verify [PROJECT]
  seed cache stat|clean [--all]

Projects use src/main.sd, tests/*.sd, seed.toml and seed.lock. A FILE.sd runs
through the compiled-script cache under SEED_BIN (default ~/.cache/seed/bin).
EOF
  exit "$status"
}

[ -x "$SEEDC_BIN" ] || die "compiler not found: $SEEDC_BIN"
[ -x "$SEEDDEPS" ] || die "dependency tool not found: $SEEDDEPS"
[ -f "$UNITS_SD" ] || die "module scanner not found: $UNITS_SD"
[ -x "$SEED0_BIN" ] || die "stage-0 interpreter not found (set SEED0_BIN)"
seed_units() {
  "$SEED0_BIN" "$UNITS_SD" -- "$1" "$2"
}

valid_name() { [[ "$1" =~ ^[a-z][a-z0-9_]*$ ]]; }
project_name_from_dir() {
  local name
  name="$(basename -- "$(realpath -m -- "$1")")"
  name="$(printf '%s' "$name" | tr '[:upper:]-' '[:lower:]_')"
  valid_name "$name" || die "project directory must yield a package name [a-z][a-z0-9_]*; pass a valid name explicitly"
  printf '%s\n' "$name"
}

# Writes one scaffolding document, replacing the project-name placeholder.
write_project_doc() {
  local path="$1" name="$2"
  mkdir -p -- "$(dirname -- "$path")"
  sed "s/{{PROJECT_NAME}}/$name/g" > "$path"
}

write_project() {
  local name="$1" dir="$2"
  valid_name "$name" || die "invalid package name '$name' (use lowercase letters, digits and underscores)"
  mkdir -p -- "$dir" || die "cannot create $dir"
  [ ! -e "$dir/seed.toml" ] || die "$dir/seed.toml already exists"
  [ ! -e "$dir/seed.lock" ] || die "$dir/seed.lock already exists"
  [ ! -e "$dir/src/main.sd" ] || die "$dir/src/main.sd already exists"
  [ ! -e "$dir/tests/smoke.sd" ] || die "$dir/tests/smoke.sd already exists"
  for existing in AGENTS.md README.md docs/PRD.md docs/SPECS.md docs/ROADMAP.md \
                  docs/CHANGELOG.md docs/DECISIONS.md docs/RELEASE.md docs/DOCS.md; do
    [ ! -e "$dir/$existing" ] || die "$dir/$existing already exists"
  done
  mkdir -p -- "$dir/src" "$dir/tests" "$dir/docs"
  cat > "$dir/seed.toml" <<EOF
[package]
name = "$name"
version = "0.1.0"

[dependencies]
EOF
  cat > "$dir/src/main.sd" <<'EOF'
//! Project entry point.
fn main() {
  print("hello from Seed");
}
EOF
  cat > "$dir/tests/smoke.sd" <<'EOF'
fn main() {
  print("smoke test passed");
}
EOF

  write_project_doc "$dir/AGENTS.md" "$name" <<'EOF'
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
EOF

  write_project_doc "$dir/README.md" "$name" <<'EOF'
# {{PROJECT_NAME}}

> Status: early development.

{{PROJECT_NAME}} is a Seed project. Replace this paragraph with the product
summary; the source of truth is [docs/PRD.md](docs/PRD.md).

## Quickstart

```sh
seed check
seed build
seed run
seed test
```

`seed check` type-checks, `seed build` publishes `build/<package>`,
`seed run` executes it, and `seed test` runs `tests/*.sd` and `tests/<case>/`.

## Layout

```
seed.toml        package name, version and dependencies
seed.lock        resolved dependency lock (commit it)
src/main.sd      program entry point
tests/           unit tests (simple files) and case tests
docs/            PRD, specs, roadmap, changelog, decisions, release checklist
```

## Documentation

- [docs/PRD.md](docs/PRD.md) — product requirements
- [docs/SPECS.md](docs/SPECS.md) — technical specification
- [docs/ROADMAP.md](docs/ROADMAP.md) — roadmap and milestones
- [docs/CHANGELOG.md](docs/CHANGELOG.md) — changes by version
- [docs/DECISIONS.md](docs/DECISIONS.md) — architecture decisions
- [docs/DOCS.md](docs/DOCS.md) — code documentation standard
- [docs/RELEASE.md](docs/RELEASE.md) — pre-tag checklist

Agents must read [AGENTS.md](AGENTS.md) first.

## Tests

```sh
seed test
```

Add a `tests/<name>.sd` file for a simple test (exit 0 passes) or a
`tests/<name>/` directory with `test.sd`, `args`, `mode` and `expected.*` for
a case test. See the Seed `docs/TESTING.md`.

## License

Add a license before distributing this project.
EOF

  write_project_doc "$dir/docs/DOCS.md" "$name" <<'EOF'
# Documentation standard

## Code comments

- `///` documents the next top-level item: `fn`, `struct`, `enum`, `resource`,
  `const` or `let`.
- `//!` documents the module and goes at the top of the file.
- Markdown is allowed inside both.
- Document every `pub` item, every struct field and every enum variant.

### Required sections

| Item | Sections |
|---|---|
| function with parameters | `# Arguments` |
| function with a non-void return | `# Returns` |
| function returning `Result`/`Option` | `# Errors` |
| `unsafe fn` | `# Safety` |
| resource, or move/ownership that is not obvious | `# Ownership` |
| non-trivial algorithm | `# Complexity` |
| deprecated item | `@deprecated X.Y.Z: name the replacement` |

### Links and examples

Link API items by name in square brackets and backticks:

```text
[`add`] [`Point`] [`module::add`]
```

Link guides with normal Markdown: `[the PRD](../docs/PRD.md)`.
- Examples use a fenced `sd` block and must be real code, not pseudocode.

```sd
/// Adds two integers.
///
/// # Arguments
/// - `a`: left operand.
/// - `b`: right operand.
///
/// # Returns
/// The sum.
pub fn add(a: int, b: int) -> int {
  return a + b;
}
```

## Generate the site

```sh
seed doc                  # writes build/doc
seed doc --check          # validates docs, sections, links and guides
seed doc --check --strict # warnings are errors; use before a tag
seed doc --out docs/html  # publish the generated site
seed doc --open           # generate and open index.html
```

`seed doc` compiles `tools/seed_doc.sd` on demand with the Seed toolchain; the
output is deterministic and works offline.

## Output

```
build/doc/index.html          landing: summary, guides, API index, search
build/doc/api/<module>.html   items with stable anchors (#fn-add, #struct-Point)
build/doc/guide/<name>.html   rendered Markdown guides
build/doc/search-index.json   client-side search data
build/doc/static/doc.css|js   offline assets
```

`docs/html/` is a generated artifact. Publish it from CI or a release job; do
not edit it by hand. Commit it only for a release, with the generated banner.

## Rules

- API facts live in `///`; product/why/roadmap live in the `.md` guides.
- Do not duplicate signatures in `SPECS.md`; link to the generated API.
- Run `seed doc --check` before every commit that changes code docs or guides.
- Run `seed doc --check --strict` before creating a tag.
EOF

  write_project_doc "$dir/docs/PRD.md" "$name" <<'EOF'
# Product Requirements Document (PRD)

> **Status: DRAFT - needs review.** This file was created by `seed new` as a
> prompt, not as a finished PRD. Agents must ask the user for the missing
> product decisions. If the user asks for a draft, derive it from the project
> structure, mark assumptions explicitly and list open questions.

## 1. Problem

What problem does this project solve, for whom, and why now?

## 2. Goals

- ...

## 3. Non-goals

- ...

## 4. Users and personas

| User | Need | Evidence |
|---|---|---|
|  |  |  |

## 5. Use cases

1. ...
2. ...

## 6. Functional requirements

| ID | Requirement | Priority |
|---|---|---|
| FR-1 |  | must |

## 7. Non-functional requirements

- Performance:
- Security and privacy:
- Compatibility:
- Operability:

## 8. Success metrics

How will we know it worked? Prefer measurable outcomes.

## 9. Constraints and assumptions

- ...

## 10. Open questions

- [ ] ...
EOF

  write_project_doc "$dir/docs/SPECS.md" "$name" <<'EOF'
# Technical Specification

Link the product goals in [PRD.md](PRD.md). This document describes *how* the
project works and must be updated before a tag.

## 1. Overview

What the system does and the main components.

## 2. Architecture

Modules, data flow and boundaries. Record non-obvious choices in
[DECISIONS.md](DECISIONS.md).

## 3. Data model

Types, invariants, ownership and lifecycle.

## 4. Interfaces

Public functions, commands, file formats, protocols or APIs. Include error
codes and compatibility notes.

## 5. Error handling

What is recoverable (`Result`/`Option`) and what is fatal. What does the user
see?

## 6. Security

Trust boundaries, untrusted input, secrets, resource limits and failure modes.

## 7. Performance

Budgets, expected load, benchmarks and known limits.

## 8. Compatibility and migration

Versioning rules, deprecations and data/schema migrations.

## 9. Test strategy

Unit and e2e coverage, fixtures, determinism and the commands that must pass.

## 10. Open questions

- [ ] ...
EOF

  write_project_doc "$dir/docs/ROADMAP.md" "$name" <<'EOF'
# Roadmap

The roadmap is directional; the PRD defines the problem and the specs define
the current contract.

## Now

- [ ] v0.1: project skeleton, first usable path.

## Next

- [ ] ...

## Later

- [ ] ...

## Milestones

| Version | Scope | Status |
|---|---|---|
| 0.1.0 | Initial skeleton | in progress |

## Risks

- ...
EOF

  write_project_doc "$dir/docs/CHANGELOG.md" "$name" <<'EOF'
# Changelog

All notable changes to this project are recorded here.
The format is based on [Keep a Changelog](https://keepachangelog.com/) and
this project follows [Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added

- Initial Seed project skeleton created by `seed new`.

### Changed

- ...

### Fixed

- ...

## Release process

Before tagging, move the `Unreleased` entries into a dated
`## [X.Y.Z] - YYYY-MM-DD` section, bump `seed.toml`, and complete
[RELEASE.md](RELEASE.md). Never tag with an empty or stale changelog.
EOF

  write_project_doc "$dir/docs/DECISIONS.md" "$name" <<'EOF'
# Decisions (ADRs)

Append one entry per decision. Do not rewrite history; supersede an entry with
a new one and link both.

## ADR-0001: Use Seed for this project

- Date: YYYY-MM-DD
- Status: accepted
- Context: ...
- Decision: ...
- Consequences: ...

## Template

```
## ADR-NNNN: Title

- Date:
- Status: proposed | accepted | superseded by ADR-NNNN
- Context: what forces are at play?
- Decision: what we will do.
- Consequences: what becomes easier or harder, and what we accept.
```
EOF

  write_project_doc "$dir/docs/RELEASE.md" "$name" <<'EOF'
# Release checklist

A tag is a promise. Do not create one until every item below is true.

## 1. Code and tests

- [ ] `seed check` passes.
- [ ] `seed build` produces the artifact from a clean tree.
- [ ] `seed test` passes (unit and case tests).
- [ ] The e2e suite passes; record the command and the result.
- [ ] No skipped tests or known-gap cases that affect the release.
- [ ] `seed.lock` is committed and resolves from a clean checkout.

## 2. Documentation

- [ ] `README.md` matches the behavior.
- [ ] `docs/PRD.md` goals and metrics are current.
- [ ] `docs/SPECS.md` interfaces, errors and compatibility are current.
- [ ] `docs/ROADMAP.md` marks what shipped.
- [ ] `docs/CHANGELOG.md` has a dated `[X.Y.Z]` section.
- [ ] `docs/DECISIONS.md` records decisions made since the last tag.
- [ ] `seed doc --check --strict` passes for code docs and guides.
- [ ] `AGENTS.md` workflow still matches the repository.

## 3. Version and compatibility

- [ ] `seed.toml` version equals the tag (`vX.Y.Z`).
- [ ] Breaking changes are documented with a migration path.
- [ ] Deprecations have a removal version.
- [ ] API/schema/format changes have compatibility notes.

## 4. Security and supply chain

- [ ] No secrets or credentials in the tree or history.
- [ ] Dependencies reviewed; lockfile updated intentionally.
- [ ] Threat model/security notes updated if the surface changed.

## 5. Release

- [ ] Tag created from a reviewed, clean commit (prefer signed).
- [ ] Release notes generated from the changelog.
- [ ] Artifacts/checksums published where applicable.
- [ ] Rollback plan and owner documented.

## 6. After the tag

- [ ] Post-release smoke check.
- [ ] Close the milestone and update the roadmap.
- [ ] Open the next `Unreleased` section.
EOF

  (cd "$dir" && "$SEEDDEPS" resolve "$PWD") || die "could not create seed.lock"
}

find_project() {
  local candidate="${1:-.}" current
  [ -d "$candidate" ] || die "project directory not found: $candidate"
  current="$(realpath -- "$candidate")"
  while :; do
    if [ -f "$current/seed.toml" ]; then
      PROJECT="$current"
      return 0
    fi
    [ "$current" != / ] || break
    current="$(dirname -- "$current")"
  done
  die "no seed.toml found from $candidate; run 'seed init' or pass a project directory"
}

read_package_name() {
  local name
  name="$(sed -n '/^\[package\][[:space:]]*$/,/^\[/ { s/^[[:space:]]*name[[:space:]]*=[[:space:]]*"\([^"]*\)"[[:space:]]*$/\1/p; }' "$PROJECT/seed.toml" | head -1)"
  valid_name "$name" || die "seed.toml has no valid [package].name"
  PACKAGE_NAME="$name"
}

read_package_kind() {
  local kind
  kind="$(sed -n '/^\[package\][[:space:]]*$/,/^\[/ { s/^[[:space:]]*kind[[:space:]]*=[[:space:]]*"\([^"]*\)"[[:space:]]*$/\1/p; }' "$PROJECT/seed.toml" | head -1)"
  [ -n "$kind" ] || kind="bin"
  case "$kind" in
    lib|bin) PACKAGE_KIND="$kind" ;;
    *) die "seed.toml has an invalid [package].kind: $kind" ;;
  esac
}

read_package_version() {
  local version
  version="$(sed -n '/^\[package\][[:space:]]*$/,/^\[/ { s/^[[:space:]]*version[[:space:]]*=[[:space:]]*"\([^"]*\)"[[:space:]]*$/\1/p; }' "$PROJECT/seed.toml" | head -1)"
  [ -n "$version" ] || die "seed.toml has no [package].version"
  [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] \
    || die "seed.toml has an invalid [package].version: $version (expected MAJOR.MINOR.PATCH)"
  PACKAGE_VERSION="$version"
}

project_entry() {
  if [ "$PACKAGE_KIND" = "lib" ]; then
    printf 'src/%s.sd\n' "$PACKAGE_NAME"
  else
    printf 'src/main.sd\n'
  fi
}

prepare_project() {
  [ -f "$PROJECT/seed.lock" ] || die "seed.lock is missing; run 'seed pkg resolve' first"
  STORE="${SEED_STORE:-$("$SEEDDEPS" --print-store --user)}"
  "$SEEDDEPS" install "$PROJECT" --store "$STORE" >/dev/null \
    || die "dependencies do not match seed.lock; run 'seed pkg resolve'"
  "$SEEDDEPS" verify "$PROJECT" --store "$STORE" >/dev/null \
    || die "dependency store verification failed"
}

copy_units() { # root, entry, destination; sets UNIT_LIST
  local root="$1" entry="$2" dest="$3" rel count=0 total=0 size
  [ ! -L "$root" ] || die "source directory cannot be a symlink: $root"
  if find "$root" -type l -print -quit | grep -q .; then
    die "source symlinks are not allowed under $root"
  fi
  UNIT_LIST="$(seed_units "$root" "$entry")" || die "source import escapes the project or is missing"
  [ -n "$UNIT_LIST" ] || die "no source files for $entry"
  while IFS= read -r rel; do
    [ -n "$rel" ] || continue
    [ ! -L "$root/$rel" ] || die "source symlinks are not allowed: $rel"
    [ -f "$root/$rel" ] || die "source is not a regular file: $rel"
    count=$((count + 1))
    size="$(stat -c '%s' -- "$root/$rel")" || die "cannot stat $rel"
    total=$((total + size))
    [ "$count" -le "$MAX_PROJECT_SOURCES" ] || die "project exceeds $MAX_PROJECT_SOURCES source files"
    [ "$total" -le "$MAX_PROJECT_BYTES" ] || die "project exceeds $MAX_PROJECT_BYTES source bytes"
    mkdir -p -- "$dest/$(dirname -- "$rel")"
    cp -- "$root/$rel" "$dest/$rel" || die "cannot snapshot $rel"
  done <<< "$UNIT_LIST"
}

materialize_dependencies() {
  local name rel files record digest source
  while IFS=$'\t' read -r name rel; do
    [ -n "$name" ] || continue
    files="$(jq -cS --arg n "$name" '.dependencies[$n].files' "$PROJECT/seed.lock")"
    record="$(jq -cS --arg n "$name" --arg p "$rel" --argjson f "$files" \
      '{files:$f,path:$p,version:""}' <<< '{}')"
    digest="$(printf '%s\n' "$record" | sha256sum | cut -c1-12)"
    source="$STORE/$name-$digest"
    [ -d "$source" ] && [ ! -L "$source" ] || die "locked dependency is missing from the store: $name"
    mkdir -p -- "$SNAPSHOT/$rel"
    cp -a -- "$source/." "$SNAPSHOT/$rel/" || die "cannot stage dependency $name"
  done < <(jq -r '.dependencies | to_entries[] | [.key,.value.path] | @tsv' "$PROJECT/seed.lock")
}

make_snapshot() {
  local entry="$1"
  SNAPSHOT="$(mktemp -d "${TMPDIR:-/tmp}/seed-project.XXXXXXXX")" || die "cannot create build snapshot"
  SOURCE_SUBDIR="$(dirname -- "$entry")"
  [ "$SOURCE_SUBDIR" != . ] || SOURCE_SUBDIR=""
  local source_root="$PROJECT"
  [ -z "$SOURCE_SUBDIR" ] || source_root="$PROJECT/$SOURCE_SUBDIR"
  copy_units "$source_root" "$(basename -- "$entry")" "$SNAPSHOT/$SOURCE_SUBDIR"
  materialize_dependencies
}

snapshot_key() {
  local entry="$1" rel
  {
    printf 'seed-project-build-v1\n'
    sha256sum -- "$SEEDC_BIN"
    sha256sum -- "$PROJECT/seed.lock"
    printf '%s\n' "$entry"
    while IFS= read -r rel; do
      [ -n "$rel" ] || continue
      printf '%s ' "$rel"
      sha256sum < "$SNAPSHOT/$SOURCE_SUBDIR/$rel"
    done <<< "$UNIT_LIST"
  } | sha256sum | cut -d' ' -f1
}

build_entry() {
  local entry="$1" output="$2" key cached meta artifact_hash extra=""
  shift 2
  local -a mode_args=("$@")
  make_snapshot "$entry"
  key="$(snapshot_key "$entry")"
  if [ ${#mode_args[@]} -gt 0 ]; then
    # The soname/version words change the image, so they belong in the key.
    key="$(printf '%s\n%s\n' "$key" "${mode_args[*]}" | sha256sum | cut -d' ' -f1)"
  fi
  mkdir -p -m 700 -- "$BUILD_CACHE" || die "cannot create project build cache"
  [ "$(stat -c '%u' "$BUILD_CACHE")" = "$(id -u)" ] || die "project build cache must belong to this user"
  [ $(( 8#$(stat -c '%a' "$BUILD_CACHE") & 022 )) -eq 0 ] || die "project build cache must not be group/world writable"
  cached="$BUILD_CACHE/$key.elf"
  meta="$BUILD_CACHE/$key.sha256"
  if [ -f "$cached" ] && [ ! -L "$cached" ] && [ -f "$meta" ] && [ ! -L "$meta" ] \
      && [ "$(cat "$meta")" = "$(sha256sum -- "$cached" | cut -d' ' -f1)" ]; then
    artifact_hash="$(cat "$meta")"
    mkdir -p -- "$(dirname -- "$output")"
    cp -- "$cached" "$output.tmp.$$" && mv -f -- "$output.tmp.$$" "$output" \
      || die "cannot publish cached build"
    chmod 755 -- "$output"
    printf 'seed: build cache hit (%s)\n' "${key:0:12}" >&2
  else
    artifact="$SNAPSHOT/.seed-artifact"
    (cd "$SNAPSHOT" && "$SEEDC_BIN" "$entry" .seed-artifact "${mode_args[@]}") \
      || die "build failed: $entry"
    [ -s "$artifact" ] || die "compiler produced no executable"
    artifact_hash="$(sha256sum -- "$artifact" | cut -d' ' -f1)"
    cp -- "$artifact" "$cached.tmp.$$" && mv -f -- "$cached.tmp.$$" "$cached" \
      || die "cannot write project build cache"
    printf '%s\n' "$artifact_hash" > "$meta.tmp.$$" && mv -f -- "$meta.tmp.$$" "$meta" \
      || die "cannot write project build cache metadata"
    mkdir -p -- "$(dirname -- "$output")"
    cp -- "$artifact" "$output.tmp.$$" && mv -f -- "$output.tmp.$$" "$output" \
      || die "cannot publish build output"
    chmod 755 -- "$output"
    printf 'seed: build cache miss (%s)\n' "${key:0:12}" >&2
  fi
  rm -rf -- "$SNAPSHOT"
  SNAPSHOT=""
}

run_check() {
  local entry="$1"
  make_snapshot "$entry"
  (cd "$SNAPSHOT" && "$SEEDC_BIN" --check "$entry") || die "check failed: $entry"
  rm -rf -- "$SNAPSHOT"; SNAPSHOT=""
  printf 'seed: check ok (%s)\n' "$entry"
}

project_command() {
  local command="$1" project_arg="" entry rel output test_count=0 rc
  shift
  # `seed run FILE.sd [args...]` is script mode, not a project. `--` is an
  # optional separator so `seed run file.sd -- -x` forwards a leading dash.
  if [ "$command" = "run" ] && [ $# -ge 1 ]; then
    case "$1" in
      *.sd)
        [ -f "$1" ] || die "no such script: $1"
        local script="$1"
        shift
        [ "${1:-}" != "--" ] || shift
        exec bash "$HERE/seed_run.sh" "$script" "$@"
        ;;
    esac
  fi
  case "$command" in
    run)
      if [ $# -gt 0 ] && [ "$1" != -- ] && [ -d "$1" ]; then project_arg="$1"; shift; fi
      ;;
    test|doc)
      # `seed test` / `seed doc` take an optional leading project; the rest of
      # the arguments go to the runner or the doc tool.
      if [ $# -gt 0 ] && [ "${1#-}" = "$1" ]; then project_arg="$1"; shift; fi
      ;;
    *)
      if [ $# -gt 0 ]; then project_arg="$1"; shift; fi
      ;;
  esac
  if [ "$command" != "test" ] && [ "$command" != "doc" ]; then
    [ $# -eq 0 ] || { [ "$command" = run ] && [ "${1:-}" = "--" ]; } || usage
  fi
  if [ "$command" = run ] && [ "${1:-}" = -- ]; then shift; fi
  find_project "${project_arg:-.}"
  read_package_name
  read_package_kind
  prepare_project
  entry="$(project_entry)"
  case "$command" in
    check)
      [ $# -eq 0 ] || usage
      run_check "$entry"
      ;;
    build)
      [ $# -eq 0 ] || usage
      if [ "$PACKAGE_KIND" = "lib" ]; then
        read_package_version
        local major real link
        major="${PACKAGE_VERSION%%.*}"
        real="lib$PACKAGE_NAME.so.$PACKAGE_VERSION"
        output="$PROJECT/build/$real"
        link="$PROJECT/build/lib$PACKAGE_NAME.so"
        [ ! -L "$PROJECT/build" ] || die "build directory cannot be a symlink"
        [ ! -L "$output" ] || die "build output cannot be a symlink"
        [ ! -e "$link" ] || [ -L "$link" ] \
          || die "refusing to replace non-symlink $link"
        [ ! -e "$PROJECT/build/lib$PACKAGE_NAME.so.$major" ] \
          || [ -L "$PROJECT/build/lib$PACKAGE_NAME.so.$major" ] \
          || die "refusing to replace non-symlink lib$PACKAGE_NAME.so.$major"
        build_entry "$entry" "$output" "lib=$PACKAGE_NAME@$PACKAGE_VERSION"
        ln -sfn "$real" "$PROJECT/build/lib$PACKAGE_NAME.so.$major" \
          || die "cannot create lib$PACKAGE_NAME.so.$major"
        ln -sfn "lib$PACKAGE_NAME.so.$major" "$link" \
          || die "cannot create $link"
        printf 'seed: built %s (soname lib%s.so.%s)\n' "$output" "$PACKAGE_NAME" "$major" >&2
      else
        output="$PROJECT/build/$PACKAGE_NAME"
        [ ! -L "$PROJECT/build" ] || die "build directory cannot be a symlink"
        [ ! -L "$output" ] || die "build output cannot be a symlink"
        build_entry "$entry" "$output"
        printf 'seed: built %s\n' "$output" >&2
      fi
      ;;
    run)
      [ "$PACKAGE_KIND" != "lib" ] || die "a library project has no main; build it with 'seed build'"
      output="$PROJECT/build/$PACKAGE_NAME"
      [ ! -L "$PROJECT/build" ] || die "build directory cannot be a symlink"
      [ ! -L "$output" ] || die "build output cannot be a symlink"
      build_entry "$entry" "$output"
      "$output" "$@"
      ;;
    test)
      local runner="$HERE/seed_test.sh"
      [ -f "$runner" ] || die "test runner not found: $runner"
      bash "$runner" --project "$PROJECT" --seedc "$SEEDC_BIN" --format plain "$@"
      ;;
    doc)
      local doc_tool="$HERE/seed_doc.sd" md_tool="$HERE/seed_doc_markdown.sd"
      [ -f "$doc_tool" ] && [ -f "$md_tool" ] ||
        die "doc tool not found: $doc_tool"
      local out_rel="build/doc" want_check=0 want_strict=0 want_private=0 want_open=0
      while [ $# -gt 0 ]; do
        case "$1" in
          --out) [ $# -ge 2 ] || usage; out_rel="$2"; shift 2 ;;
          --check) want_check=1; shift ;;
          --strict) want_strict=1; shift ;;
          --private) want_private=1; shift ;;
          --open) want_open=1; shift ;;
          *) usage ;;
        esac
      done
      local out_abs tmp rc
      case "$out_rel" in
        /*) out_abs="$out_rel" ;;
        *) out_abs="$PROJECT/$out_rel" ;;
      esac
      tmp=$(mktemp -d "${TMPDIR:-/tmp}/seed-doc.XXXXXXXX") || die "cannot create temp directory"
      "$SEEDC_BIN" "$doc_tool" "$tmp/seed_doc" || { rm -rf "$tmp"; die "doc tool compile failed"; }
      chmod +x "$tmp/seed_doc"
      if [ "$want_check" -eq 0 ]; then
        mkdir -p "$out_abs/api" "$out_abs/guide" "$out_abs/static" ||
          { rm -rf "$tmp"; die "cannot create $out_abs"; }
      fi
      {
        printf 'project=.\n'
        printf 'out=%s\n' "$out_rel"
        printf 'check=%s\n' "$want_check"
        printf 'strict=%s\n' "$want_strict"
        printf 'private=%s\n' "$want_private"
      } > "$tmp/doc.conf"
      rc=0
      ( cd "$PROJECT" && "$tmp/seed_doc" "$tmp/doc.conf" ) || rc=$?
      rm -rf "$tmp"
      if [ "$want_open" -eq 1 ] && [ "$rc" -eq 0 ]; then
        if command -v xdg-open >/dev/null 2>&1; then
          xdg-open "$out_abs/index.html" >/dev/null 2>&1 || true
        elif command -v open >/dev/null 2>&1; then
          open "$out_abs/index.html" >/dev/null 2>&1 || true
        fi
      fi
      exit "$rc"
      ;;
    *) usage ;;
  esac
}

command="${1:-}"
[ "$command" != "--help" ] && [ "$command" != "-h" ] && [ "$command" != "help" ] || usage 0
[ -n "$command" ] || usage
# A first positional argument that is a .sd file is script mode, even when the
# dispatcher is called directly (not through the installed `seed` wrapper).
case "$command" in
  *.sd)
    [ -f "$command" ] || die "no such script: $command"
    shift
    [ "${1:-}" != "--" ] || shift
    exec bash "$HERE/seed_run.sh" "$command" "$@"
    ;;
esac
shift
case "$command" in
  new)
    [ $# -ge 1 ] && [ $# -le 2 ] || usage
    name="$1"; dir="${2:-$1}"
    [ ! -e "$dir" ] || die "destination already exists: $dir"
    write_project "$name" "$dir"
    printf 'seed: created project %s at %s\n' "$name" "$dir"
    ;;
  init)
    [ $# -le 1 ] || usage
    dir="${1:-.}"
    write_project "$(project_name_from_dir "$dir")" "$dir"
    printf 'seed: initialized project at %s\n' "$dir"
    ;;
  check|build|run|test|doc) project_command "$command" "$@" ;;
  cache)
    exec bash "$HERE/seed_run.sh" cache "$@"
    ;;
  pkg)
    sub="${1:-}"; [ -n "$sub" ] || usage; shift
    project_arg="${1:-.}"; [ $# -le 1 ] || usage
    find_project "$project_arg"
    case "$sub" in
      resolve) "$SEEDDEPS" resolve "$PROJECT" ;;
      install)
        store="${SEED_STORE:-$("$SEEDDEPS" --print-store --user)}"
        "$SEEDDEPS" install "$PROJECT" --store "$store" ;;
      verify)
        store="${SEED_STORE:-$("$SEEDDEPS" --print-store --user)}"
        "$SEEDDEPS" verify "$PROJECT" --store "$store" ;;
      *) usage ;;
    esac
    ;;
  *) usage ;;
esac
