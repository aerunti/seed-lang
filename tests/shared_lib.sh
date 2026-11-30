#!/usr/bin/env bash
# Shared Seed library gate (x86-64 Linux).
#
# A source with no `main` and at least one `pub fn` builds as an ET_DYN shared
# object by default. An executable declares the library with `extern fn ... from
# "libmath.so"`, links it dynamically, and calls the exported functions.
set -u
set -o pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CC="${CC:-cc}"
CFLAGS="${STAGE0_CFLAGS:--std=c11 -O2 -Wall -Wextra}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

fail() { echo "shared-lib: FAIL $*" >&2; exit 1; }

NAT="${SEEDC:-}"
if [ -z "$NAT" ] || [ ! -x "$NAT" ]; then
  SEED0="${SEED0_BIN:-$ROOT/bootstrap/seed0}"
  if [ ! -x "$SEED0" ]; then
    "$CC" $CFLAGS -I "$ROOT/bootstrap" "$ROOT"/bootstrap/*.c \
      -o "$TMP/seed0" 2>"$TMP/seed0.err" || fail "stage-0 build failed"
    SEED0="$TMP/seed0"
  fi
  (cd "$ROOT" && "$SEED0" compiler/seedc.sd -- compiler/seedc.sd "$TMP/seedc" \
      2>"$TMP/seedc.err") || fail "seedc did not compile under seed0"
  chmod +x "$TMP/seedc"
  NAT="$TMP/seedc"
fi

cat >"$TMP/libmath.sd" <<'EOF'
pub fn seed_add(a: int, b: int) -> int {
  return a + b;
}

pub fn seed_mul(a: int, b: int) -> int {
  return a * b;
}
EOF

# No mode word: the no-main + pub-fn policy makes this a shared object.
(cd "$TMP" && "$NAT" libmath.sd libmath.so) || fail "library build failed"
readelf -h "$TMP/libmath.so" 2>/dev/null | grep -q 'Type:.*DYN' \
  || fail "libmath.so is not ET_DYN"
readelf -d "$TMP/libmath.so" 2>/dev/null | grep -q 'SONAME.*libmath.so' \
  || fail "libmath.so has no SONAME"
readelf -d "$TMP/libmath.so" 2>/dev/null | grep -q 'HASH' \
  || fail "libmath.so has no dynamic hash"

cat >"$TMP/app.sd" <<'EOF'
extern fn seed_add(a: int, b: int) -> int from "libmath.so";
extern fn seed_mul(a: int, b: int) -> int from "libmath.so";

fn main() {
  unsafe {
    print(seed_add(2, 3));
    print(seed_mul(4, 5));
  }
}
EOF

(cd "$TMP" && "$NAT" app.sd app) || fail "executable build failed"
chmod +x "$TMP/app"
readelf -d "$TMP/app" 2>/dev/null | grep -q 'NEEDED.*libmath.so' \
  || fail "the executable does not depend on libmath.so"

out="$(cd "$TMP" && LD_LIBRARY_PATH=. ./app)" \
  || fail "the executable did not run"
[ "$out" = "$(printf '5\n20')" ] \
  || fail "unexpected output: [$out]"

# The explicit mode word remains available and produces the same shape.
(cd "$TMP" && "$NAT" libmath.sd libmath-explicit.so shared) \
  || fail "explicit shared build failed"
readelf -h "$TMP/libmath-explicit.so" 2>/dev/null | grep -q 'Type:.*DYN' \
  || fail "explicit shared output is not ET_DYN"

# A `kind = "lib"` project builds the shared object through the installed
# project workflow by default.
PROJ="$TMP/proj"
mkdir -p "$PROJ/src" "$PROJ/tests"
cat >"$PROJ/seed.toml" <<'EOF'
[package]
name = "math"
version = "0.1.0"
kind = "lib"

[dependencies]
EOF
cat >"$PROJ/seed.lock" <<'EOF'
{"dependencies":{},"package":{"name":"math","version":"0.1.0"}}
EOF
cp "$TMP/libmath.sd" "$PROJ/src/math.sd"
(cd "$PROJ" && SEEDC_BIN="$NAT" \
   SEEDDEPS="$ROOT/tools/seeddeps.sh" \
   SEED_UNITS_SH="$ROOT/tools/seed_units.sh" \
   SEED_PROJECT_CACHE="$TMP/project-cache" \
   bash "$ROOT/tools/seed_project.sh" build .) \
  || fail "library project build failed"
readelf -h "$PROJ/build/libmath.so" 2>/dev/null | grep -q 'Type:.*DYN' \
  || fail "the library project did not produce an ET_DYN libmath.so"

echo "shared-lib: ok"
