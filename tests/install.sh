#!/usr/bin/env bash
# N7a "reproducible installation and first use": install the toolchain into a
# temporary prefix and compile + run a program with the *installed* `seed`,
# asserting the output and the error paths.
set -u
set -o pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
if ! TMP="$(mktemp -d)"; then
  echo "install: cannot create a temporary directory" >&2
  exit 1
fi
trap 'if [ "${KEEP_INSTALL_TMP:-0}" = 1 ]; then echo "install: preserved $TMP"; else rm -rf "$TMP"; fi' EXIT
fail=0
fail_case() { echo "FAIL $*"; fail=$((fail + 1)); }

[ -x "$ROOT/bootstrap/seed0" ] \
  || make -C "$ROOT/bootstrap" seed0 >/dev/null 2>&1 \
  || { echo "install: FAIL — the stage-0 (seed0) build failed" >&2; exit 1; }
"$ROOT/bootstrap/seed0" "$ROOT/tools/seed/seed_install.sd" -- \
  "$TMP/prefix" --cache "${SEED_BUILD_CACHE:-$TMP/cache}" \
  >"$TMP/install.out" 2>"$TMP/install.err" \
  || { echo "install: FAIL — the install step failed"; sed 's/^/  /' "$TMP/install.err"; exit 1; }
[ -x "$TMP/prefix/bin/seed" ] || fail_case "bin/seed missing or not executable"
[ -x "$TMP/prefix/lib/seed/seedc" ] || fail_case "lib/seed/seedc missing or not executable"

# A6: the installed tool reports the release tag the manual quotes.
want_version="$(cat "$ROOT/VERSION" 2>/dev/null)"
got_version="$("$TMP/prefix/bin/seed" --version 2>&1)"
if [ "$got_version" != "seed $want_version" ]; then
  fail_case "seed --version printed [$got_version], want [seed $want_version]"
fi

printf 'fn main() { print("installed"); }\n' > "$TMP/hi.sd"
if (cd "$TMP" && ./prefix/bin/seed hi.sd) >"$TMP/hi.out" 2>"$TMP/hi.err"; then
  [ "$(cat "$TMP/hi.out")" = "installed" ] \
    || fail_case "seed hi.sd printed '$(cat "$TMP/hi.out")', want 'installed'"
else
  fail_case "the installed seed could not run hi.sd: $(cat "$TMP/hi.err")"
fi
[ ! -e "$TMP/hi" ] || fail_case "single-file mode left a binary next to the source"
# -o output path
if (cd "$TMP" && ./prefix/bin/seed hi.sd -o other) >/dev/null 2>&1; then
  [ -x "$TMP/other" ] || fail_case "-o did not write the output path"
else
  fail_case "seed -o failed"
fi
# error paths: no input, unknown option, missing source
(cd "$TMP" && ./prefix/bin/seed) >/dev/null 2>&1
[ "$?" -eq 2 ] || fail_case "seed with no input did not exit 2"
(cd "$TMP" && ./prefix/bin/seed --nope hi.sd) >/dev/null 2>&1
[ "$?" -eq 2 ] || fail_case "seed with an unknown option did not exit 2"
(cd "$TMP" && ./prefix/bin/seed no_such.sd) >/dev/null 2>&1
[ "$?" -ne 0 ] || fail_case "seed on a missing source did not fail"
# a rejected program must not produce a binary
printf 'fn main() { let x = "a" + 1; }\n' > "$TMP/bad.sd"
(cd "$TMP" && ./prefix/bin/seed bad.sd) >/dev/null 2>&1
[ "$?" -ne 0 ] || fail_case "seed accepted an invalid program"
[ -e "$TMP/bad" ] && fail_case "seed left a binary for a rejected program"

# Unified project commands use only files shipped in the installation. The
# import points at a declared local dependency and is rebuilt from the store.
if ! "$TMP/prefix/bin/seed" new demo "$TMP/demo" >"$TMP/new.out" 2>"$TMP/new.err"; then
  fail_case "seed new failed: $(cat "$TMP/new.out" "$TMP/new.err")"
fi
mkdir -p "$TMP/demo/src/deps/math"
cat > "$TMP/demo/seed.toml" <<'EOF'
[package]
name = "demo"
version = "0.1.0"

[dependencies]
math = "src/deps/math"
EOF
cat > "$TMP/demo/src/deps/math/math.sd" <<'EOF'
pub fn add(a: int, b: int) -> int { return a + b; }
EOF
cat > "$TMP/demo/src/main.sd" <<'EOF'
import "deps/math/math.sd";
fn main() {
  let user_args = args();
  if len(user_args) == 0 {
    print(add(20, 22));
  } else {
    print(get(ref user_args, 0));
  }
}
EOF
cat > "$TMP/demo/tests/smoke.sd" <<'EOF'
fn main() { print("project test passed"); }
EOF
if (cd "$TMP/demo" && SEED_STORE="$TMP/store" XDG_CACHE_HOME="$TMP/xdg-cache" "$TMP/prefix/bin/seed" pkg resolve &&
    SEED_STORE="$TMP/store" XDG_CACHE_HOME="$TMP/xdg-cache" "$TMP/prefix/bin/seed" pkg install &&
    SEED_STORE="$TMP/store" XDG_CACHE_HOME="$TMP/xdg-cache" "$TMP/prefix/bin/seed" check &&
    SEED_STORE="$TMP/store" XDG_CACHE_HOME="$TMP/xdg-cache" "$TMP/prefix/bin/seed" build &&
    [ "$(SEED_STORE="$TMP/store" XDG_CACHE_HOME="$TMP/xdg-cache" "$TMP/prefix/bin/seed" run)" = "42" ] &&
    [ "$(SEED_STORE="$TMP/store" XDG_CACHE_HOME="$TMP/xdg-cache" "$TMP/prefix/bin/seed" run -- forwarded)" = "forwarded" ] &&
    SEED_STORE="$TMP/store" XDG_CACHE_HOME="$TMP/xdg-cache" "$TMP/prefix/bin/seed" test &&
    SEED_STORE="$TMP/store" XDG_CACHE_HOME="$TMP/xdg-cache" "$TMP/prefix/bin/seed" build &&
    SEED_STORE="$TMP/store" XDG_CACHE_HOME="$TMP/xdg-cache" "$TMP/prefix/bin/seed" pkg verify) \
    >"$TMP/project.out" 2>"$TMP/project.err"; then
  :
else
  fail_case "installed project commands failed: $(cat "$TMP/project.out" "$TMP/project.err")"
fi
[ -x "$TMP/demo/build/demo" ] || fail_case "project build did not create build/demo"
[ -f "$TMP/demo/seed.lock" ] || fail_case "pkg resolve did not create seed.lock"
grep -q 'build cache hit' "$TMP/project.err" || fail_case "seed run did not reuse the project build cache"

mkdir "$TMP/init-project"
if ! "$TMP/prefix/bin/seed" init "$TMP/init-project" >"$TMP/init.out" 2>"$TMP/init.err" ||
   [ ! -f "$TMP/init-project/src/main.sd" ] || [ ! -f "$TMP/init-project/seed.lock" ]; then
  fail_case "seed init did not create a project in an existing directory"
fi

# Project diagnostics and failure statuses are part of the installed interface.
cp "$TMP/demo/src/main.sd" "$TMP/main.good"
printf 'import "missing.sd";\nfn main() { print("unreachable"); }\n' > "$TMP/demo/src/main.sd"
if (cd "$TMP/demo" && SEED_STORE="$TMP/store" XDG_CACHE_HOME="$TMP/xdg-cache" \
    "$TMP/prefix/bin/seed" check) >"$TMP/missing.out" 2>"$TMP/missing.err"; then
  fail_case "seed check accepted a missing import"
elif ! grep -q 'imported module not found' "$TMP/missing.err"; then
  fail_case "missing import did not explain the source path: $(cat "$TMP/missing.err")"
fi
cp "$TMP/main.good" "$TMP/demo/src/main.sd"

printf 'fn main() { die("expected test failure"); }\n' > "$TMP/demo/tests/fail.sd"
if (cd "$TMP/demo" && SEED_STORE="$TMP/store" XDG_CACHE_HOME="$TMP/xdg-cache" \
    "$TMP/prefix/bin/seed" test) >"$TMP/failtest.out" 2>"$TMP/failtest.err"; then
  fail_case "seed test returned success for a failing test program"
elif ! grep -q 'test failed (tests/fail.sd): exit 1' "$TMP/failtest.err"; then
  fail_case "seed test failure did not identify the test: $(cat "$TMP/failtest.err")"
fi

# pkg verify is read-only and detects malformed manifests and changed sources.
if ! "$TMP/prefix/bin/seed" new invalid "$TMP/invalid" >/dev/null 2>&1; then
  fail_case "could not create invalid-manifest fixture"
else
  echo 'this is not a manifest line' >> "$TMP/invalid/seed.toml"
  if (cd "$TMP/invalid" && SEED_STORE="$TMP/store" "$TMP/prefix/bin/seed" pkg verify) \
      >"$TMP/invalid.out" 2>"$TMP/invalid.err"; then
    fail_case "pkg verify accepted a malformed manifest"
  elif ! grep -q 'seed deps: refused' "$TMP/invalid.err"; then
    fail_case "malformed manifest did not produce a dependency diagnostic"
  fi
fi
echo '# changed after resolve' >> "$TMP/demo/src/deps/math/math.sd"
if (cd "$TMP/demo" && SEED_STORE="$TMP/store" "$TMP/prefix/bin/seed" pkg verify) \
    >"$TMP/drift.out" 2>"$TMP/drift.err"; then
  fail_case "pkg verify accepted source drift from seed.lock"
elif ! grep -q 'differ from seed.lock' "$TMP/drift.err"; then
  fail_case "lock drift did not identify the required resolve: $(cat "$TMP/drift.err")"
fi

[ "$fail" -eq 0 ] || { echo "install: FAIL"; exit 1; }
echo "install: ok (legacy compile and installed project commands work)"
