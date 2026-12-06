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

# The SONAME is the basename, never the output path (a build/ prefix must not
# leak into the identity).
mkdir -p "$TMP/build"
(cd "$TMP" && "$NAT" libmath.sd build/libmath.so) \
  || fail "subdirectory shared build failed"
readelf -d "$TMP/build/libmath.so" 2>/dev/null | grep -q 'SONAME.*\[libmath.so\]' \
  || fail "the SONAME is not the output basename"

# Versioned library: libver=MAJOR.MINOR.PATCH pins the ABI in the SONAME, and
# libname=NAME supplies the identity when the output file is versioned.
(cd "$TMP" && "$NAT" libmath.sd libmath.so.1.2.3 lib=math@1.2.3) \
  || fail "versioned shared build failed"
readelf -d "$TMP/libmath.so.1.2.3" 2>/dev/null | grep -q 'SONAME.*\[libmath.so.1\]' \
  || fail "the versioned SONAME is not libmath.so.1"
readelf -S "$TMP/libmath.so.1.2.3" 2>/dev/null | grep -q '\.seed' \
  || fail "the versioned library has no .seed section"
info="$("$NAT" --lib-info "$TMP/libmath.so.1.2.3")" \
  || fail "lib-info did not read the versioned library"
case "$info" in
  *"version=1.2.3"*) ;;
  *) fail "lib-info did not report version=1.2.3: [$info]" ;;
esac
case "$info" in
  *"soname=libmath.so.1"*) ;;
  *) fail "lib-info did not report soname=libmath.so.1: [$info]" ;;
esac
case "$info" in
  *"abi=seed-abi-1"*) ;;
  *) fail "lib-info did not report abi=seed-abi-1: [$info]" ;;
esac
# GNU symbol versioning: the exported symbols belong to seed-abi-1 and the
# loader can select that node by name.
readelf -d "$TMP/libmath.so.1.2.3" 2>/dev/null | grep -q 'VERSYM' \
  || fail "the versioned library has no DT_VERSYM"
readelf -d "$TMP/libmath.so.1.2.3" 2>/dev/null | grep -q 'VERDEFNUM.*2' \
  || fail "the versioned library has no DT_VERDEFNUM 2"
cat >"$TMP/dv.c" <<'EOF'
#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdio.h>
int main(int argc, char **argv) {
  void *h = dlopen(argv[1], RTLD_NOW);
  if (!h) { printf("dlopen: %s\n", dlerror()); return 1; }
  void *f = dlvsym(h, argv[2], argv[3]);
  printf("%s\n", f ? "found" : "not-found");
  return f ? 0 : 2;
}
EOF
"$CC" -o "$TMP/dv" "$TMP/dv.c" -ldl 2>"$TMP/dv.err" \
  || fail "the dlvsym probe did not compile"
ln -sfn libmath.so.1.2.3 "$TMP/libmath.so.1"
[ "$("$TMP/dv" "$TMP/libmath.so.1" seed_add seed-abi-1)" = "found" ] \
  || fail "dlvsym did not find seed_add at seed-abi-1"
[ "$("$TMP/dv" "$TMP/libmath.so.1" seed_add seed-abi-2)" = "not-found" ] \
  || fail "dlvsym found seed_add at seed-abi-2"
# The app pins the major ABI in its extern declaration.
cat >"$TMP/app-versioned.sd" <<'EOF'
extern fn seed_add(a: int, b: int) -> int from "libmath.so.1";
extern fn seed_mul(a: int, b: int) -> int from "libmath.so.1";

fn main() {
  unsafe {
    print(seed_add(2, 3));
    print(seed_mul(4, 5));
  }
}
EOF
ln -sfn libmath.so.1.2.3 "$TMP/libmath.so.1"
(cd "$TMP" && "$NAT" app-versioned.sd app-versioned) \
  || fail "versioned executable build failed"
chmod +x "$TMP/app-versioned"
readelf -d "$TMP/app-versioned" 2>/dev/null | grep -q 'NEEDED.*libmath.so.1' \
  || fail "the versioned executable does not depend on libmath.so.1"
out="$(cd "$TMP" && LD_LIBRARY_PATH=. ./app-versioned)" \
  || fail "the versioned executable did not run"
[ "$out" = "$(printf '5\n20')" ] \
  || fail "unexpected versioned output: [$out]"

# --lib-check ties the app's NEEDED names to the provided libraries.
lc="$("$NAT" --lib-check "$TMP/app-versioned" "$TMP/libmath.so.1")" \
  || fail "lib-check rejected the matching library"
case "$lc" in
  *"lib-check: ok"*) ;;
  *) fail "lib-check did not report ok: [$lc]" ;;
esac
printf '%s\n' "$TMP/libmath.so.1" >"$TMP/libs.txt"
lc="$("$NAT" --lib-check "$TMP/app-versioned" "@$TMP/libs.txt")" \
  || fail "lib-check rejected the @list form"
case "$lc" in
  *"lib-check: ok"*) ;;
  *) fail "lib-check did not report ok for @list: [$lc]" ;;
esac
# The executable carries the ABI tag, and a library built for a different ABI
# is refused before the loader sees the pair.
"$NAT" --lib-info "$TMP/app-versioned" | grep -q 'abi=seed-abi-1' \
  || fail "the executable does not carry the ABI tag"
(cd "$TMP" && "$NAT" libmath.sd libmath-badabi.so lib=math@1.2.3 abi=seed-abi-2) \
  || fail "the mismatched-ABI library did not build"
if "$NAT" --lib-check "$TMP/app-versioned" "$TMP/libmath-badabi.so" \
    >"$TMP/lc-abi.log" 2>&1; then
  fail "lib-check accepted a library from another ABI"
fi
grep -q 'uses seed-abi-2' "$TMP/lc-abi.log" \
  || fail "lib-check did not name the ABI mismatch"
if "$NAT" --lib-check "$TMP/app-versioned" >"$TMP/lc-missing.log" 2>&1; then
  fail "lib-check accepted a missing provider"
fi
grep -q 'needs libmath.so.1' "$TMP/lc-missing.log" \
  || fail "lib-check did not name the missing dependency"

# An app built against a different major is refused at check time.
cat >"$TMP/app-wrongabi.sd" <<'EOF'
extern fn seed_add(a: int, b: int) -> int from "libmath.so.2";

fn main() {
  unsafe { print(seed_add(2, 3)); }
}
EOF
(cd "$TMP" && "$NAT" app-wrongabi.sd app-wrongabi) \
  || fail "the mismatched executable did not build"
if "$NAT" --lib-check "$TMP/app-wrongabi" "$TMP/libmath.so.1" \
    >"$TMP/lc-wrong.log" 2>&1; then
  fail "lib-check accepted a mismatched major"
fi
grep -q 'does not need it' "$TMP/lc-wrong.log" \
  || fail "lib-check did not explain the mismatch"

# An invalid version is refused instead of producing a wrong identity.
if (cd "$TMP" && "$NAT" libmath.sd bad.so libver=1.x.3 libname=math) \
    >"$TMP/badver.log" 2>&1; then
  fail "an invalid libver was accepted"
fi
grep -q 'invalid libver' "$TMP/badver.log" \
  || fail "the invalid libver diagnostic is missing"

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
if [ ! -x "$ROOT/.build/seeddeps" ]; then
  "$NAT" "$ROOT/tools/seed/seeddeps.sd" "$ROOT/.build/seeddeps" \
    || fail "cannot compile seeddeps"
  chmod +x "$ROOT/.build/seeddeps"
fi
if [ ! -x "$ROOT/.build/seed_project" ]; then
  "$NAT" "$ROOT/tools/seed/seed_project.sd" "$ROOT/.build/seed_project" \
    || fail "cannot compile seed_project"
  chmod +x "$ROOT/.build/seed_project"
fi
(cd "$PROJ" && SEED_ROOT="$ROOT" SEEDC="$NAT" \
   SEEDDEPS="$ROOT/.build/seeddeps" \
   SEED_TEST_RUNNER="$ROOT/tools/seed_test.sh" \
   SEED_RUNNER="$ROOT/tools/seed_run.sh" \
   SEED_DOC_TOOL="$ROOT/tools/seed_doc.sd" \
   "$ROOT/.build/seed_project" build .) \
  2>"$TMP/project.log" || fail "library project build failed"
readelf -h "$PROJ/build/libmath.so" 2>/dev/null | grep -q 'Type:.*DYN' \
  || fail "the library project did not produce an ET_DYN libmath.so"
[ -e "$PROJ/build/libmath.so.0.1.0" ] \
  || fail "the library project did not publish libmath.so.0.1.0"
[ -L "$PROJ/build/libmath.so.0" ] && [ -L "$PROJ/build/libmath.so" ] \
  || fail "the library project did not create the major/unversioned symlinks"
readelf -d "$PROJ/build/libmath.so" 2>/dev/null | grep -q 'SONAME.*\[libmath.so.0\]' \
  || fail "the project SONAME is not libmath.so.0"
grep -q 'soname libmath.so.0' "$TMP/project.log" \
  || fail "the project build did not report the soname"

echo "shared-lib: ok"
