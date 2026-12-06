#!/usr/bin/env bash
# Regression test for tools/seed_doc.sd: extraction, --check, HTML output and
# the failure paths. No Python.
set -u
set -o pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
SEEDC=${SEEDC:-$ROOT/.build/seedc}
if [ ! -x "$SEEDC" ]; then
  echo "seed doc tool: skip (compiler not found: $SEEDC)"
  exit 0
fi

TMP=$(mktemp -d "${TMPDIR:-/tmp}/seed-doc-tool.XXXXXXXX")
trap 'rm -rf -- "$TMP"' EXIT
PROJ="$TMP/docproj"
TOOL="$TMP/seed_doc"
mkdir -p "$PROJ/src" "$PROJ/docs"

"$SEEDC" "$ROOT/tools/seed_doc.sd" "$TOOL" || { echo "seed_doc_tool: tool compile failed" >&2; exit 1; }
chmod +x "$TOOL"

cat > "$PROJ/seed.toml" <<'EOF'
[package]
name = "docproj"
version = "0.1.0"

[dependencies]
EOF
cat > "$PROJ/README.md" <<'EOF'
# docproj

A documentation fixture. See [the PRD](docs/PRD.md).

```sh
seed test
```
EOF
cat > "$PROJ/docs/PRD.md" <<'EOF'
# PRD

## Goals

- Demonstrate `seed doc`.

| Item | Value |
|---|---|
| status | draft |
EOF
cat > "$PROJ/src/lib.sd" <<'EOF'
//! Math helpers for the fixture.

/// Adds two integers.
///
/// # Arguments
/// - `a`: left operand.
/// - `b`: right operand.
///
/// # Returns
/// The sum.
///
/// # Examples
/// ```sd
/// print(add(1, 2));
/// ```
pub fn add(a: int, b: int) -> int {
  return a + b;
}

/// A copyable point.
///
/// # Ownership
/// Copyable; no cleanup.
pub struct Point {
  /// Horizontal coordinate.
  x: int;
  /// Vertical coordinate.
  y: int;
}
EOF
cat > "$PROJ/src/main.sd" <<'EOF'
//! Fixture entry point.
fn main() {
  print("docproj");
}
EOF

fail() { echo "seed_doc_tool: $*" >&2; exit 1; }

write_conf() {
  local check="$1" strict="$2"
  printf 'project=.\nout=build/doc\ncheck=%s\nstrict=%s\nprivate=0\n' "$check" "$strict" > "$TMP/doc.conf"
}

write_conf 1 1
( cd "$PROJ" && "$TOOL" "$TMP/doc.conf" ) > "$TMP/check.out" 2> "$TMP/check.err" ||
  { cat "$TMP/check.err" >&2; fail "check --strict failed"; }
grep -q '0 errors' "$TMP/check.out" || fail "check summary missing"

mkdir -p "$PROJ/build/doc/api" "$PROJ/build/doc/guide" "$PROJ/build/doc/static"
write_conf 0 0
( cd "$PROJ" && "$TOOL" "$TMP/doc.conf" ) > "$TMP/gen.out" 2> "$TMP/gen.err" ||
  { cat "$TMP/gen.err" >&2; fail "generation failed"; }
for file in index.html api/lib.html api/main.html guide/PRD.html guide/README.html \
            search-index.json static/doc.css static/doc.js; do
  [ -f "$PROJ/build/doc/$file" ] || fail "missing generated $file"
done
grep -q 'id="fn-add"' "$PROJ/build/doc/api/lib.html" || fail "missing fn anchor"
grep -q 'id="struct-Point"' "$PROJ/build/doc/api/lib.html" || fail "missing struct anchor"
grep -q '<table>' "$PROJ/build/doc/guide/PRD.html" || fail "markdown table missing"
grep -q 'api/lib.html#fn-add' "$PROJ/build/doc/index.html" || fail "index API link missing"
grep -q 'guide/PRD.html' "$PROJ/build/doc/index.html" || fail "index guide link missing"

cat >> "$PROJ/src/lib.sd" <<'EOF'

pub fn undocumented(x: int) -> int {
  return x;
}
EOF
write_conf 1 1
( cd "$PROJ" && "$TOOL" "$TMP/doc.conf" ) > "$TMP/bad.out" 2>&1
[ "$?" -eq 1 ] || { cat "$TMP/bad.err" >&2; fail "undocumented pub item did not fail"; }
grep -q "public fn 'undocumented' has no" "$TMP/bad.out" || fail "missing undocumented diagnostic"

sed -i 's#docs/PRD.md#docs/MISSING.md#' "$PROJ/README.md"
write_conf 1 0
( cd "$PROJ" && "$TOOL" "$TMP/doc.conf" ) > "$TMP/link.out" 2>&1
[ "$?" -eq 1 ] || { cat "$TMP/link.err" >&2; fail "broken guide link did not fail"; }
grep -q 'broken documentation link' "$TMP/link.out" || fail "missing link diagnostic"

echo "seed doc tool: ok"
