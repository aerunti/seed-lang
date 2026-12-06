#!/usr/bin/env bash
# N0.3 - dependency/store integrity of tools/seed/seeddeps.sd with no Python.
# Covers the exit criteria that the shell twin had not exercised: a symlinked
# ancestor of a dependency (not only a symlink inside it), a lock that diverged
# from the manifest, a tampered store, `.` path refusal and the file limit.
set -u
set -o pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SEEDC=${SEEDC:-$ROOT/.build/seedc}
[ -x "$SEEDC" ] || make -C "$ROOT" toolchain >/dev/null 2>&1 \
  || { echo "seeddeps: compiler not found: $SEEDC" >&2; exit 1; }
if ! TMP="$(mktemp -d)"; then
  echo "seeddeps: failed to create a temporary directory" >&2
  exit 1
fi
trap 'rm -rf "$TMP"' EXIT
DEPS="$TMP/seeddeps"
"$SEEDC" "$ROOT/tools/seed/seeddeps.sd" "$DEPS" \
  || { echo "seeddeps: cannot compile tools/seed/seeddeps.sd" >&2; exit 1; }
chmod +x "$DEPS"

pass=0
fail=0

ok() { pass=$((pass + 1)); }

bad() {
  echo "FAIL $1"
  shift
  for line in "$@"; do echo "  $line"; done
  fail=$((fail + 1))
}

mkproj() { # mkproj DIR
  local p="$1"
  mkdir -p "$p/lib/lib"
  cat > "$p/seed.toml" <<'EOF'
[package]
name = "proj"
version = "0.1.0"

[dependencies]
lib = "lib/lib"
EOF
  cat > "$p/lib/lib/add.sd" <<'EOF'
fn add(a: int, b: int) -> int {
  return a + b;
}
EOF
}

# 1. resolve: canonical lock, one dependency, one source
p="$TMP/happy"
mkproj "$p"
if "$DEPS" resolve "$p" >"$TMP/out" 2>"$TMP/err" && [ -f "$p/seed.lock" ] &&
   [ "$(jq '.dependencies | length' "$p/seed.lock")" = 1 ] &&
   [ "$(jq '[.dependencies[].files | length] | add' "$p/seed.lock")" = 1 ]; then
  ok
else
  bad "resolve did not write the expected lock" "$(cat "$TMP/out" "$TMP/err")"
fi

# 2. install and verify a good store
if "$DEPS" install "$p" --store "$TMP/store" >"$TMP/out" 2>"$TMP/err" &&
   "$DEPS" verify "$p" --store "$TMP/store" >"$TMP/out" 2>"$TMP/err"; then
  ok
else
  bad "install/verify of a good store failed" "$(cat "$TMP/out" "$TMP/err")"
fi

# 3. a symlinked ancestor of the dependency path is refused (N0.3 ancestor gap)
p="$TMP/ancestor"
mkproj "$p"
mkdir -p "$TMP/outside"
cp -r "$p/lib/lib/." "$TMP/outside/"
rm -rf "$p/lib"
ln -s "$TMP/outside" "$p/lib"
if out="$("$DEPS" resolve "$p" 2>&1)"; then
  bad "symlinked ancestor accepted" "$out"
elif grep -q 'symlink in dependency path' <<< "$out" && [ ! -e "$p/seed.lock" ]; then
  ok
else
  bad "symlinked ancestor refused without the expected diagnostic" "$out"
fi

# 4. a symlink inside the dependency is refused (existing rule, kept)
p="$TMP/inside"
mkproj "$p"
ln -s add.sd "$p/lib/lib/alias.sd"
if out="$("$DEPS" resolve "$p" 2>&1)"; then
  bad "symlink inside the dependency accepted" "$out"
elif grep -q 'symlink in dependency' <<< "$out"; then
  ok
else
  bad "symlink inside refused without the expected diagnostic" "$out"
fi

# 5. a path with '..' is refused before any scan
p="$TMP/dotdot"
mkproj "$p"
sed -i 's#lib = "lib/lib"#lib = "../outside"#' "$p/seed.toml"
if out="$("$DEPS" resolve "$p" 2>&1)"; then
  bad "path with '..' accepted" "$out"
elif grep -q "path with '..'" <<< "$out"; then
  ok
else
  bad "path with '..' refused without the expected diagnostic" "$out"
fi

# 6. install refuses when the dependency changed after resolve
p="$TMP/diverged"
mkproj "$p"
"$DEPS" resolve "$p" >/dev/null 2>&1 &&
  "$DEPS" install "$p" --store "$TMP/store2" >/dev/null 2>&1
printf '\nfn extra() -> int { return 1; }\n' >> "$p/lib/lib/add.sd"
if out="$("$DEPS" install "$p" --store "$TMP/store2" 2>&1)"; then
  bad "diverged dependency installed" "$out"
elif grep -q 'manifest or dependencies differ' <<< "$out"; then
  ok
else
  bad "diverged dependency refused without the expected diagnostic" "$out"
fi

# 7. verify catches a tampered store
p="$TMP/tampered"
mkproj "$p"
"$DEPS" resolve "$p" >/dev/null 2>&1 &&
  "$DEPS" install "$p" --store "$TMP/store3" >/dev/null 2>&1
entry="$(find "$TMP/store3" -maxdepth 1 -type d -name 'lib-*' | head -1)"
printf '// tampered\n' >> "$entry/add.sd"
if out="$("$DEPS" verify "$p" --store "$TMP/store3" 2>&1)"; then
  bad "tampered store verified" "$out"
elif grep -q 'inconsistent store' <<< "$out"; then
  ok
else
  bad "tampered store refused without the expected diagnostic" "$out"
fi

# 8. the 64-file limit is enforced
p="$TMP/many"
mkproj "$p"
i=1
while [ "$i" -le 64 ]; do
  : > "$p/lib/lib/f$i.sd"
  i=$((i + 1))
done
if out="$("$DEPS" resolve "$p" 2>&1)"; then
  bad "dependency over the file limit accepted" "$out"
elif grep -q 'more than 64 files' <<< "$out"; then
  ok
else
  bad "file limit refused without the expected diagnostic" "$out"
fi

# 9. install-bin keys the artifact by name, version, target and abi
p="$TMP/binproj"
mkproj "$p"
"$DEPS" resolve "$p" >/dev/null 2>"$TMP/err" || bad "binproj resolve failed" "$(cat "$TMP/err")"
printf 'binary' > "$TMP/appbin"
chmod 755 "$TMP/appbin"
found=0
if "$DEPS" install-bin "$p" "$TMP/appbin" --store "$TMP/binstore" \
     --target x86_64-linux --abi seed-abi-1 >"$TMP/out" 2>"$TMP/err"; then
  for f in "$TMP/binstore/bin/proj-0.1.0-x86_64-linux-seed-abi-1-"*; do
    [ -f "$f" ] && found=1
  done
  if [ "$found" = 1 ] && [ "$(jq -r '.binaries | length // 0' "$p/seed.lock")" = 1 ]; then
    ok
  else
    bad "install-bin did not use the versioned target/abi key" "$(cat "$TMP/out")"
  fi
else
  bad "install-bin failed" "$(cat "$TMP/out" "$TMP/err")"
fi

echo "seeddeps: pass=$pass fail=$fail"
if [ "$fail" -ne 0 ]; then
  echo "seeddeps: failed"
  exit 1
fi
echo "seeddeps: ok (resolve, install, verify, ancestor/symlink, diverged lock, tampered store, limits, install-bin key)"
