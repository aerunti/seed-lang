#!/usr/bin/env bash
# Library pilots for the E3/E4/E5 decision (critical path phase 3).
#
# Each runnable pilot is compiled and its exact stdout compared with the golden.
# e3_stack_generic.sd is the target form of the E3 pilot: it must be refused
# with the recorded diagnostic, because the bounded E3 subset cannot yet put a
# `List[T]` field under a generic function. On macos-arm64 the E4/E5 forms are
# refused by design (fail-closed); those cases are reported as SKIP there.
#
# Usage: SEEDC=/path/to/seedc SEED_TEST_TARGET=macos-arm64 bash run_pilots.sh
# Prints production line counts (non-empty, non-comment) for the measurement.
set -u
set -o pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SEEDC="${SEEDC:-$ROOT/.build/seedc}"
TARGET="${SEED_TEST_TARGET:-}"
TMP="$(mktemp -d)" || exit 1
trap 'rm -rf "$TMP"' EXIT

[ -x "$SEEDC" ] || { echo "pilots: missing compiler $SEEDC" >&2; exit 1; }

TO=""
if command -v timeout >/dev/null 2>&1; then TO="timeout 30"; fi
if command -v gtimeout >/dev/null 2>&1; then TO="gtimeout 30"; fi

pass=0
skip=0
fail=0
mode=()
if [ -n "$TARGET" ]; then mode=("$TARGET"); fi

for name in e3_stack_concrete e4_fold_value e4_fold_loop e5_closure e5_plain; do
  if ! "$SEEDC" "$ROOT/experiments/pilots/$name.sd" "$TMP/$name" "${mode[@]}" \
       2>"$TMP/$name.err"; then
    if [ -n "$TARGET" ] && [ "${TARGET#macos}" != "$TARGET" ] &&
       grep -q 'not supported on macos-arm64' "$TMP/$name.err"; then
      echo "SKIP $name (macos-arm64 refuses the E4/E5 forms by design)"
      skip=$((skip + 1))
      continue
    fi
    echo "FAIL $name (compile): $(cat "$TMP/$name.err")"
    fail=$((fail + 1))
    continue
  fi
  chmod +x "$TMP/$name"
  if command -v codesign >/dev/null 2>&1; then
    codesign --force --sign - "$TMP/$name" >/dev/null 2>&1 || true
  fi
  if ! (cd "$TMP" && $TO "./$name") >"$TMP/$name.out" 2>"$TMP/$name.runerr"; then
    echo "FAIL $name (run): $(cat "$TMP/$name.runerr")"
    fail=$((fail + 1))
    continue
  fi
  if ! cmp -s "$ROOT/experiments/pilots/$name.out" "$TMP/$name.out"; then
    echo "FAIL $name (stdout): $(cat "$TMP/$name.out")"
    fail=$((fail + 1))
    continue
  fi
  pass=$((pass + 1))
done

rc=0
"$SEEDC" --check "$ROOT/experiments/pilots/e3_stack_generic.sd" \
  >/dev/null 2>"$TMP/generic.err" || rc=$?
want="$(cat "$ROOT/experiments/pilots/e3_stack_generic.err")"
if [ "$rc" -eq 0 ]; then
  echo "FAIL e3_stack_generic (accepted; the bounded subset changed)"
  fail=$((fail + 1))
elif ! grep -F -q "$want" "$TMP/generic.err"; then
  echo "FAIL e3_stack_generic (diagnostic): $(cat "$TMP/generic.err")"
  fail=$((fail + 1))
else
  pass=$((pass + 1))
fi

prod_lines() {
  awk 'BEGIN{n=0} { line=$0; sub(/^[ \t]+/, "", line);
                    if (line != "" && substr(line,1,2) != "//") n++ }
       END{print n}' "$1"
}

echo "pilots: production lines (non-empty, non-comment)"
for name in e3_stack_concrete e3_stack_generic e4_fold_value e4_fold_loop \
            e5_closure e5_plain; do
  printf '  %-22s %3d\n' "$name" "$(prod_lines "$ROOT/experiments/pilots/$name.sd")"
done

if [ "$fail" -ne 0 ]; then
  echo "pilots: pass=$pass skip=$skip fail=$fail"
  exit 1
fi
echo "pilots: ok ($pass cases, $skip skipped; E3 generic form is refused as recorded)"
