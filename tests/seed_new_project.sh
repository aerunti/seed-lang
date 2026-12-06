#!/usr/bin/env bash
# Regression test for the `seed new` project scaffold: the mandatory documents
# exist, AGENTS.md carries the commit/tag rules, and the generated smoke test
# runs through `seed test`.
set -u
set -o pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
SEEDC=${SEEDC:-$ROOT/.build/seedc}
SEEDDEPS=${SEEDDEPS:-$ROOT/.build/seeddeps}
SEED_UNITS_SD=${SEED_UNITS_SD:-$ROOT/tools/seed/seed_units.sd}
SEED_APP=${SEED_APP:-$ROOT/.build/seed_project}
SEED_TEST_BIN=${SEED_TEST_BIN:-$ROOT/.build/seed_test}
[ -x "$SEEDC" ] || { echo "seed_new_project: compiler not found: $SEEDC" >&2; exit 1; }
TARGET=""
[ "$(uname -s)" = "Darwin" ] && TARGET="macos-arm64"
sign_bin() {
  if [ -n "$TARGET" ] && command -v codesign >/dev/null 2>&1; then
    codesign --force --sign - "$1" >/dev/null 2>&1 || true
  fi
}
if [ ! -x "$SEEDDEPS" ]; then
  "$SEEDC" "$ROOT/tools/seed/seeddeps.sd" "$SEEDDEPS" $TARGET \
    || { echo "seed_new_project: cannot compile seeddeps" >&2; exit 1; }
  chmod +x "$SEEDDEPS"
  sign_bin "$SEEDDEPS"
fi
if [ ! -x "$SEED_APP" ]; then
  "$SEEDC" "$ROOT/tools/seed/seed_project.sd" "$SEED_APP" $TARGET \
    || { echo "seed_new_project: cannot compile seed_project" >&2; exit 1; }
  chmod +x "$SEED_APP"
  sign_bin "$SEED_APP"
fi
if [ ! -x "$SEED_TEST_BIN" ]; then
  "$SEEDC" "$ROOT/tools/seed/seed_test.sd" "$SEED_TEST_BIN" $TARGET \
    || { echo "seed_new_project: cannot compile seed_test" >&2; exit 1; }
  chmod +x "$SEED_TEST_BIN"
  sign_bin "$SEED_TEST_BIN"
fi
export SEED_ROOT="$ROOT" SEEDC="$SEEDC" SEEDDEPS="$SEEDDEPS"
export SEED_TEST_RUNNER="$SEED_TEST_BIN" SEED_RUNNER="$ROOT/.build/seed_run"
export SEED_DOC_TOOL="$ROOT/tools/seed_doc.sd"

TMP=$(mktemp -d "${TMPDIR:-/tmp}/seed-new-project.XXXXXXXX")
trap 'rm -rf -- "$TMP"' EXIT
PROJ="$TMP/docsproj"

"$SEED_APP" new docsproj "$PROJ" > "$TMP/new.out" 2> "$TMP/new.err"
rc=$?
[ "$rc" -eq 0 ] || { echo "seed_new_project: seed new failed ($rc)" >&2; cat "$TMP/new.err" >&2; exit 1; }

for file in AGENTS.md README.md docs/PRD.md docs/SPECS.md docs/ROADMAP.md \
            docs/CHANGELOG.md docs/DECISIONS.md docs/RELEASE.md docs/DOCS.md \
            seed.toml seed.lock; do
  [ -f "$PROJ/$file" ] || { echo "seed_new_project: missing $file" >&2; exit 1; }
done

grep -q 'seed-lang' "$PROJ/AGENTS.md" || { echo "seed_new_project: AGENTS lacks seed-lang link" >&2; exit 1; }
grep -q 'seed-libs' "$PROJ/AGENTS.md" || { echo "seed_new_project: AGENTS lacks seed-libs link" >&2; exit 1; }
grep -q 'docs/CHANGELOG.md' "$PROJ/AGENTS.md" || { echo "seed_new_project: AGENTS lacks changelog" >&2; exit 1; }
grep -q 'Never create a tag' "$PROJ/AGENTS.md" || { echo "seed_new_project: AGENTS lacks tag rule" >&2; exit 1; }
grep -q 'seed test' "$PROJ/AGENTS.md" || { echo "seed_new_project: AGENTS lacks test rule" >&2; exit 1; }
grep -q 'e2e' "$PROJ/AGENTS.md" || { echo "seed_new_project: AGENTS lacks e2e rule" >&2; exit 1; }
grep -q 'DRAFT' "$PROJ/docs/PRD.md" || { echo "seed_new_project: PRD lacks draft rule" >&2; exit 1; }
grep -q 'Unreleased' "$PROJ/docs/CHANGELOG.md" || { echo "seed_new_project: CHANGELOG lacks Unreleased" >&2; exit 1; }
grep -q 'seed doc --check' "$PROJ/AGENTS.md" || { echo "seed_new_project: AGENTS lacks doc check" >&2; exit 1; }
grep -q 'docs/DOCS.md' "$PROJ/AGENTS.md" || { echo "seed_new_project: AGENTS lacks DOCS.md" >&2; exit 1; }

"$SEED_APP" test "$PROJ" > "$TMP/test.out" 2> "$TMP/test.err"
rc=$?
[ "$rc" -eq 0 ] || { echo "seed_new_project: seed test failed ($rc)" >&2; cat "$TMP/test.err" >&2; exit 1; }
grep -q 'tests passed (1)' "$TMP/test.out" || { echo "seed_new_project: unexpected test summary" >&2; cat "$TMP/test.out" >&2; exit 1; }

"$SEED_APP" doc "$PROJ" --check --strict > "$TMP/doc.out" 2> "$TMP/doc.err"
rc=$?
[ "$rc" -eq 0 ] || { echo "seed_new_project: seed doc --check failed ($rc)" >&2; cat "$TMP/doc.err" >&2; exit 1; }
grep -q 'seed doc:' "$TMP/doc.out" || { echo "seed_new_project: missing doc summary" >&2; cat "$TMP/doc.out" >&2; exit 1; }

echo "seed new project: ok"
