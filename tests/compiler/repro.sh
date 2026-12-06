#!/usr/bin/env bash
# Self-host repro in ~20 s: compiles a "parse-only seedc" (lexer+parser+
# AST, no emitter) with seedc under the stage-0 (seed0 — no Python on this
# path) and compares the AST printed by the generated binary with the
# reviewed golden in goldens/repro_ast_m.out (N9 P6: the golden replaced
# the interpreter as oracle).
set -u
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/timeout.sh"
CC="${CC:-cc}"
COMPILE_TIMEOUT="${SEED_TEST_COMPILE_TIMEOUT:-120}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
status=0

SEEDC="$ROOT/compiler/seedc.sd"
printf 'fn main() {\n  print(1);\n}\n' > "$TMP/m.sd"

# stage-0 cocoon: prefer an existing seed0; otherwise build it from the tree.
STAGE0="${SEED0:-$ROOT/bootstrap/seed0}"
if [ ! -x "$STAGE0" ]; then
  STAGE0="$TMP/seed0"
  if ! "$CC" -std=c11 -O2 -Wall -Wextra -I "$ROOT/bootstrap" \
       "$ROOT"/bootstrap/*.c -o "$STAGE0" 2>"$TMP/stage0.err"; then
    echo "repro: FAIL — the stage-0 (seed0) build failed:"
    sed 's/^/  /' "$TMP/stage0.err"
    exit 1
  fi
fi

echo "repro: step 1 — seedc under seed0 compiles parseonly.sd"
if ! (cd "$ROOT" && timeout "$COMPILE_TIMEOUT" "$STAGE0" "$SEEDC" -- \
      tests/compiler/parseonly.sd "$TMP/pc.elf" 2>"$TMP/build.err"); then
  echo "repro: FAIL in build"; sed 's/^/  /' "$TMP/build.err"; exit 1
fi
chmod +x "$TMP/pc.elf"

echo "repro: step 2 — reviewed golden AST vs binary AST"
golden="$ROOT/tests/compiler/goldens/repro_ast_m.out"
if [ ! -f "$golden" ]; then
  echo "repro: FAIL — golden missing ($golden)"
  exit 1
fi
"$TMP/pc.elf" "$TMP/m.sd" >"$TMP/got" 2>&1
if ! diff -u "$golden" "$TMP/got"; then
  echo "repro: FAIL — the binary produces an AST different from the golden"
  exit 1
fi
echo "repro: ok (parser self-host, no Python)"
