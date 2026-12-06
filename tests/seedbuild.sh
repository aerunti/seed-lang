#!/usr/bin/env bash
# N0.3 — store/cache integrity of tools/seed/seedbuild.sd. The Python-era
# regressions (tests/test_regressions.py) retired with the tool in N9 P7;
# these are their shell twins: cache hit, corruption refused, toolchain
# change, source change, imported-module change, symlink at an entry,
# concurrent builds.
set -u
set -o pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
SEED0="$ROOT/bootstrap/seed0"
if [ ! -x "$SEED0" ]; then
  make -C "$ROOT/bootstrap" seed0 >/dev/null || { echo "seedbuild: FAIL no seed0" >&2; exit 1; }
fi
TARGET_FLAGS=""
case "$(uname -s)/$(uname -m)" in
  Darwin/arm64) TARGET_FLAGS="--target macos-arm64" ;;
esac

fail() { echo "seedbuild: FAIL $*" >&2; exit 1; }
run_build() { # run_build <source> <out> <cache> <log> [env...]
  local src="$1" out="$2" cache="$3" log="$4"; shift 4
  (cd "$ROOT" && env "$@" timeout 900 "$SEED0" tools/seed/seedbuild.sd -- build "$src" \
     --out "$out" --cache "$cache" $TARGET_FLAGS) >"$log.out" 2>"$log.err"
}

CACHE="$TMP/cache"
SRC="$TMP/hello.sd"
printf 'fn main() { print(7); }\n' > "$SRC"

# 1. cold compiler + first artifact are misses; the artifact runs.
run_build "$ROOT/compiler/seedc.sd" "$TMP/seedc" "$CACHE" "$TMP/cold" \
  || fail "cold compiler build: $(cat "$TMP/cold.err")"
run_build "$SRC" "$TMP/hello" "$CACHE" "$TMP/first" \
  || fail "first artifact build: $(cat "$TMP/first.err")"
chmod +x "$TMP/hello"
[ "$("$TMP/hello")" = "7" ] || fail "artifact output is not 7"

# 2. same source and toolchain: hit, same bytes.
cp "$TMP/hello" "$TMP/hello.first"
run_build "$SRC" "$TMP/hello" "$CACHE" "$TMP/hit" || fail "hit build: $(cat "$TMP/hit.err")"
grep -q '^seed build: hit' "$TMP/hit.out" || fail "second build was not a hit"
cmp -s "$TMP/hello.first" "$TMP/hello" || fail "hit artifact differs"

# 3. every small (artifact) entry is corrupted: each must be refused, not
#    consumed. Corrupting all of them makes the test independent of which
#    key the build resolves to.
for f in $(find "$CACHE" -type f -size -100k); do
  size="$(stat -c%s "$f")"
  printf '\377' | dd of="$f" bs=1 seek=$((size - 1)) conv=notrunc status=none
done
run_build "$SRC" "$TMP/hello" "$CACHE" "$TMP/corrupt" \
  || fail "rebuild after corruption: $(cat "$TMP/corrupt.err")"
grep -q '^seed build: miss' "$TMP/corrupt.out" || fail "corrupted entry was consumed"
[ "$("$TMP/hello")" = "7" ] || fail "artifact after corruption is wrong"

# 4. a toolchain/policy change invalidates the compiler cache.
run_build "$SRC" "$TMP/hello" "$CACHE" "$TMP/toolchain" SEED_STACK=4096 \
  || fail "build under a changed toolchain: $(cat "$TMP/toolchain.err")"
grep -q '^seed build: miss' "$TMP/toolchain.out" || fail "toolchain change did not invalidate"

# 5. a source change invalidates the artifact cache.
printf 'fn main() { print(8); }\n' > "$SRC"
run_build "$SRC" "$TMP/hello" "$CACHE" "$TMP/source" \
  || fail "build after source change: $(cat "$TMP/source.err")"
grep -q '^seed build: miss' "$TMP/source.out" || fail "source change did not invalidate"
chmod +x "$TMP/hello"
[ "$("$TMP/hello")" = "8" ] || fail "artifact after source change is wrong"

# 5b. an imported module is part of the key: changing it invalidates the
#     artifact, not only the main source.
IMP="$TMP/import_main.sd"
printf 'pub fn n() -> int { return 1; }\n' > "$TMP/mod_a.sd"
printf 'import "mod_a.sd";\nfn main() { print(n()); }\n' > "$IMP"
run_build "$IMP" "$TMP/imp" "$CACHE" "$TMP/imp1" \
  || fail "build with an import: $(cat "$TMP/imp1.err")"
chmod +x "$TMP/imp"
[ "$("$TMP/imp")" = "1" ] || fail "import build output is not 1"
run_build "$IMP" "$TMP/imp" "$CACHE" "$TMP/imp2" \
  || fail "second import build: $(cat "$TMP/imp2.err")"
grep -q '^seed build: hit' "$TMP/imp2.out" || fail "unchanged import build was not a hit"
printf 'pub fn n() -> int { return 2; }\n' > "$TMP/mod_a.sd"
run_build "$IMP" "$TMP/imp" "$CACHE" "$TMP/imp3" \
  || fail "build after import change: $(cat "$TMP/imp3.err")"
grep -q '^seed build: miss' "$TMP/imp3.out" || fail "imported-module change did not invalidate"
chmod +x "$TMP/imp"
[ "$("$TMP/imp")" = "2" ] || fail "artifact after import change is wrong"

# 5c. an import in a subdirectory is part of the closure too: the snapshot keeps
#     the layout, and changing the nested module invalidates the artifact.
SUBDIR="$TMP/subapp"
mkdir -p "$SUBDIR/libs/lib/src"
printf 'pub fn n() -> int { return 5; }\n' > "$SUBDIR/libs/lib/src/lib.sd"
printf 'import "libs/lib/src/lib.sd";\nfn main() { print(n()); }\n' > "$SUBDIR/main.sd"
run_build "$SUBDIR/main.sd" "$TMP/sub" "$CACHE" "$TMP/sub1" \
  || fail "build with a subdirectory import: $(cat "$TMP/sub1.err")"
chmod +x "$TMP/sub"
[ "$("$TMP/sub")" = "5" ] || fail "subdirectory import output is not 5"
run_build "$SUBDIR/main.sd" "$TMP/sub" "$CACHE" "$TMP/sub2" \
  || fail "second subdirectory build: $(cat "$TMP/sub2.err")"
grep -q '^seed build: hit' "$TMP/sub2.out" || fail "subdirectory rebuild was not a hit"
printf 'pub fn n() -> int { return 6; }\n' > "$SUBDIR/libs/lib/src/lib.sd"
run_build "$SUBDIR/main.sd" "$TMP/sub" "$CACHE" "$TMP/sub3" \
  || fail "build after nested import change: $(cat "$TMP/sub3.err")"
grep -q '^seed build: miss' "$TMP/sub3.out" || fail "nested import change did not invalidate"
chmod +x "$TMP/sub"
[ "$("$TMP/sub")" = "6" ] || fail "artifact after nested import change is wrong"

# 6. entries replaced by symlinks are refused (magic/digest) and the target
#    is never written through.
target="$TMP/outside"
printf 'not an artifact\n' > "$target"
before="$(sha256sum "$target")"
for f in $(find "$CACHE" -type f -size -100k); do
  rm -f "$f"
  ln -s "$target" "$f"
done
run_build "$SRC" "$TMP/hello" "$CACHE" "$TMP/symlink" \
  || fail "build with symlinked entries: $(cat "$TMP/symlink.err")"
[ "$(sha256sum "$target")" = "$before" ] || fail "symlink target was written through"
chmod +x "$TMP/hello"
[ "$("$TMP/hello")" = "8" ] || fail "artifact after symlink entry is wrong"

# 7. simultaneous builds of one source: both succeed, same bytes, valid entry.
rm -rf "$CACHE"; mkdir -m 700 "$CACHE"
run_build "$ROOT/compiler/seedc.sd" "$TMP/seedc" "$CACHE" "$TMP/warm" \
  || fail "warm compiler for concurrency: $(cat "$TMP/warm.err")"
run_build "$SRC" "$TMP/a" "$CACHE" "$TMP/a" & p1=$!
run_build "$SRC" "$TMP/b" "$CACHE" "$TMP/b" & p2=$!
wait "$p1" || fail "concurrent build A"
wait "$p2" || fail "concurrent build B"
cmp -s "$TMP/a" "$TMP/b" || fail "concurrent artifacts differ"
run_build "$SRC" "$TMP/c" "$CACHE" "$TMP/after" \
  || fail "build after concurrency: $(cat "$TMP/after.err")"
grep -q '^seed build: hit' "$TMP/after.out" || fail "cache entry invalid after concurrency"
cmp -s "$TMP/a" "$TMP/c" || fail "artifact after concurrency differs"

echo "seedbuild: ok (hit, corruption, toolchain, source, import, nested import, symlink, concurrency)"
