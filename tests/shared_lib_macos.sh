#!/usr/bin/env bash
# shared_lib_macos.sh - macOS arm64 shared-library gate.
#
# A source with no `main` and at least one `pub fn` builds an MH_DYLIB by
# default under the `macos-arm64` target; `shared-macos-arm64` forces it. The
# writer emits LC_ID_DYLIB, an export trie and dyld bind information. An
# executable links the dylib through `extern fn ... from "libmath.dylib"`, and
# dyld loads one shared copy at run time.
#
# The macOS image comes from seed0, which is the path the existing arm64 smoke
# uses: the native seedc's Mach-O path is not a supported build route.
set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT" || exit 1

if [ "$(uname -s)" != "Darwin" ] || [ "$(uname -m)" != "arm64" ]; then
  echo "shared-lib-macos: skipped (requires macOS arm64)"
  exit 0
fi
command -v codesign >/dev/null 2>&1 || { echo "shared-lib-macos: codesign is required" >&2; exit 1; }
command -v otool >/dev/null 2>&1 || { echo "shared-lib-macos: otool is required" >&2; exit 1; }
command -v xcrun >/dev/null 2>&1 || { echo "shared-lib-macos: xcrun is required" >&2; exit 1; }

TMP=$(mktemp -d "${TMPDIR:-/tmp}/seed-shared.XXXXXX") || exit 1
trap 'rm -rf "$TMP"' EXIT

fail() {
  echo "shared-lib-macos: FAIL - $1" >&2
  if [ -f "$TMP/compile.log" ]; then sed 's/^/  /' "$TMP/compile.log" >&2; fi
  exit 1
}

make -C bootstrap seed0 >"$TMP/bootstrap.log" 2>&1 \
  || { echo "shared-lib-macos: bootstrap failed" >&2; sed 's/^/  /' "$TMP/bootstrap.log" >&2; exit 1; }
SEED0="$ROOT/bootstrap/seed0"

cat >"$TMP/libmath.sd" <<'EOF'
pub fn seed_add(a: int, b: int) -> int {
  return a + b;
}

pub fn seed_mul(a: int, b: int) -> int {
  return a * b;
}
EOF

# No `shared` mode word: under the macos-arm64 target the no-main + pub-fn
# policy makes this a dylib.
(cd "$TMP" && "$SEED0" "$ROOT/compiler/seedc.sd" -- libmath.sd libmath.dylib macos-arm64) \
  >"$TMP/compile.log" 2>&1 || fail "the library did not build"
[ -f "$TMP/libmath.dylib" ] || fail "libmath.dylib was not written"

otool -hv "$TMP/libmath.dylib" | grep -q 'DYLIB' \
  || fail "libmath.dylib is not MH_DYLIB"
otool -l "$TMP/libmath.dylib" | grep -q 'LC_ID_DYLIB' \
  || fail "libmath.dylib has no LC_ID_DYLIB"
otool -l "$TMP/libmath.dylib" | grep -q 'name libmath.dylib' \
  || fail "LC_ID_DYLIB does not name libmath.dylib"
xcrun dyld_info -exports "$TMP/libmath.dylib" | grep -q '_seed_add' \
  || fail "libmath.dylib does not export _seed_add"
codesign -s - -f "$TMP/libmath.dylib" >/dev/null 2>&1 \
  || fail "ad-hoc signing the dylib failed"

cat >"$TMP/app.sd" <<'EOF'
extern fn seed_add(a: int, b: int) -> int from "libmath.dylib";
extern fn seed_mul(a: int, b: int) -> int from "libmath.dylib";

fn main() {
  unsafe {
    print(seed_add(2, 3));
    print(seed_mul(4, 5));
  }
}
EOF

(cd "$TMP" && "$SEED0" "$ROOT/compiler/seedc.sd" -- app.sd app macos-arm64) \
  >>"$TMP/compile.log" 2>&1 || fail "the executable did not build"
chmod +x "$TMP/app"
otool -L "$TMP/app" | grep -q 'libmath.dylib' \
  || fail "the executable does not link libmath.dylib"
codesign -s - -f "$TMP/app" >/dev/null 2>&1 \
  || fail "ad-hoc signing the executable failed"

out="$(cd "$TMP" && DYLD_LIBRARY_PATH=. ./app)" \
  || fail "the executable did not run"
[ "$out" = "$(printf '5\n20')" ] \
  || fail "unexpected output: [$out]"

# The explicit mode word remains available and produces the same shape.
(cd "$TMP" && "$SEED0" "$ROOT/compiler/seedc.sd" -- libmath.sd libmath-explicit.dylib shared-macos-arm64) \
  >>"$TMP/compile.log" 2>&1 || fail "the explicit shared-macos-arm64 build failed"
otool -hv "$TMP/libmath-explicit.dylib" | grep -q 'DYLIB' \
  || fail "the explicit dylib is not MH_DYLIB"

# Versioned dylib: the install name carries the major ABI, and the version
# fields carry the package version.
(cd "$TMP" && "$SEED0" "$ROOT/compiler/seedc.sd" -- libmath.sd libmath.1.2.3.dylib \
  shared-macos-arm64 libver=1.2.3 libname=math) \
  >>"$TMP/compile.log" 2>&1 || fail "the versioned dylib did not build"
otool -l "$TMP/libmath.1.2.3.dylib" | grep -q 'name libmath.1.dylib' \
  || fail "LC_ID_DYLIB does not name libmath.1.dylib"
otool -l "$TMP/libmath.1.2.3.dylib" | grep -A1 'current version' | grep -q '1.2.3' \
  || fail "LC_ID_DYLIB current version is not 1.2.3"
otool -l "$TMP/libmath.1.2.3.dylib" | grep -A1 'compatibility version' | grep -q '1.0.0' \
  || fail "LC_ID_DYLIB compatibility version is not 1.0.0"
info="$("$SEED0" "$ROOT/compiler/seedc.sd" -- --lib-info "$TMP/libmath.1.2.3.dylib")" \
  || fail "lib-info did not read the versioned dylib"
case "$info" in
  *"name=libmath.1.dylib"*) ;;
  *) fail "lib-info did not report name=libmath.1.dylib: [$info]" ;;
esac
case "$info" in
  *"version=1.2.3"*) ;;
  *) fail "lib-info did not report version=1.2.3: [$info]" ;;
esac
codesign -s - -f "$TMP/libmath.1.2.3.dylib" >/dev/null 2>&1 \
  || fail "ad-hoc signing the versioned dylib failed"
ln -sfn libmath.1.2.3.dylib "$TMP/libmath.1.dylib"

cat >"$TMP/app-versioned.sd" <<'EOF'
extern fn seed_add(a: int, b: int) -> int from "libmath.1.dylib";
extern fn seed_mul(a: int, b: int) -> int from "libmath.1.dylib";

fn main() {
  unsafe {
    print(seed_add(2, 3));
    print(seed_mul(4, 5));
  }
}
EOF
(cd "$TMP" && "$SEED0" "$ROOT/compiler/seedc.sd" -- app-versioned.sd app-versioned macos-arm64) \
  >>"$TMP/compile.log" 2>&1 || fail "the versioned executable did not build"
chmod +x "$TMP/app-versioned"
otool -L "$TMP/app-versioned" | grep -q 'libmath.1.dylib' \
  || fail "the versioned executable does not link libmath.1.dylib"
codesign -s - -f "$TMP/app-versioned" >/dev/null 2>&1 \
  || fail "ad-hoc signing the versioned executable failed"
out="$(cd "$TMP" && DYLD_LIBRARY_PATH=. ./app-versioned)" \
  || fail "the versioned executable did not run"
[ "$out" = "$(printf '5\n20')" ] \
  || fail "unexpected versioned output: [$out]"

lc="$("$SEED0" "$ROOT/compiler/seedc.sd" -- --lib-check "$TMP/app-versioned" "$TMP/libmath.1.dylib")" \
  || fail "lib-check rejected the matching dylib"
case "$lc" in
  *"lib-check: ok"*) ;;
  *) fail "lib-check did not report ok: [$lc]" ;;
esac
if "$SEED0" "$ROOT/compiler/seedc.sd" -- --lib-check "$TMP/app-versioned" \
    "$TMP/libmath.dylib" >"$TMP/lc-wrong.log" 2>&1; then
  fail "lib-check accepted the unversioned dylib for a versioned app"
fi
grep -q 'does not need it' "$TMP/lc-wrong.log" \
  || fail "lib-check did not explain the dylib mismatch"

echo "shared-lib-macos: ok"
