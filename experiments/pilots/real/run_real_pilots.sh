#!/usr/bin/env bash
# Real-consumer pilots for the E3/E4/E5 decision.
#
# These replace the simplified stand-ins: Stack over int and FsOut reused by
# two modules, the shipped flat_tree preorder/subtree_size pair, and the real
# sortfield sf_key/sf_sort. Positive cases run and compare stdout; the target
# forms that the bounded subsets cannot express are expected refusals with a
# recorded diagnostic, so the measurement says exactly what is missing.
set -u
set -o pipefail
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
SEEDC="${SEEDC:-$ROOT/.build/seedc}"
TARGET="${SEED_TEST_TARGET:-}"
TMP="$(mktemp -d)" || exit 1
trap 'rm -rf "$TMP"' EXIT

[ -x "$SEEDC" ] || { echo "pilots: missing compiler $SEEDC" >&2; exit 1; }
[ -d "$ROOT/../seed-libs/fs/src" ] || {
  echo "pilots: missing sibling seed-libs at $ROOT/../seed-libs" >&2; exit 1; }

TO=""
command -v timeout >/dev/null 2>&1 && TO="timeout 30"
command -v gtimeout >/dev/null 2>&1 && TO="gtimeout 30"
mode=()
[ -n "$TARGET" ] && mode=("$TARGET")

pass=0
fail=0
skip=0

run_ok() { # name expected
  local name="$1" want="$2"
  if ! "$SEEDC" "$ROOT/experiments/pilots/real/$name.sd" "$TMP/$name" "${mode[@]}" \
       2>"$TMP/$name.err"; then
    echo "FAIL $name (compile): $(cat "$TMP/$name.err")"
    fail=$((fail + 1))
    return
  fi
  chmod +x "$TMP/$name"
  command -v codesign >/dev/null 2>&1 && codesign --force --sign - "$TMP/$name" >/dev/null 2>&1 || true
  if ! (cd "$TMP" && $TO "./$name") >"$TMP/$name.out" 2>"$TMP/$name.runerr"; then
    echo "FAIL $name (run): $(cat "$TMP/$name.runerr")"
    fail=$((fail + 1))
    return
  fi
  if ! cmp -s "$ROOT/experiments/pilots/real/$want" "$TMP/$name.out"; then
    echo "FAIL $name (stdout): $(cat "$TMP/$name.out")"
    fail=$((fail + 1))
    return
  fi
  pass=$((pass + 1))
}

refuse() { # name
  local name="$1" want rc=0
  want="$(cat "$ROOT/experiments/pilots/real/$name.err")"
  "$SEEDC" --check "$ROOT/experiments/pilots/real/$name.sd" \
    >/dev/null 2>"$TMP/refuse.err" || rc=$?
  if [ "$rc" -eq 0 ]; then
    echo "FAIL $name (accepted; the bounded subset changed)"
    fail=$((fail + 1))
  elif ! grep -F -q "$want" "$TMP/refuse.err"; then
    echo "FAIL $name (diagnostic): $(cat "$TMP/refuse.err")"
    fail=$((fail + 1))
  else
    pass=$((pass + 1))
  fi
}

run_ok e3_stack_fsout_baseline e3_stack_fsout_baseline.out
run_ok e3_stack_generic_struct e3_stack_generic_struct.out
run_ok e4_flat_tree_baseline e4_flat_tree_baseline.out

# Real sortfield package: build and sort by field 1.
if ! "$SEEDC" "$ROOT/../seed-libs/sortfield.sd" "$TMP/sortfield" "${mode[@]}" \
     2>"$TMP/sortfield.err"; then
  echo "FAIL sortfield (compile): $(cat "$TMP/sortfield.err")"
  fail=$((fail + 1))
else
  chmod +x "$TMP/sortfield"
  command -v codesign >/dev/null 2>&1 && codesign --force --sign - "$TMP/sortfield" >/dev/null 2>&1 || true
  printf 'pear 2\napple 3\nfig 1\n' > "$TMP/sf.txt"
  if ! (cd "$TMP" && $TO ./sortfield --field 1 sf.txt) >"$TMP/sf.out" 2>"$TMP/sf.runerr"; then
    echo "FAIL sortfield (run): $(cat "$TMP/sf.runerr")"
    fail=$((fail + 1))
  elif ! cmp -s "$ROOT/experiments/pilots/real/sortfield_run.out" "$TMP/sf.out"; then
    echo "FAIL sortfield (stdout): $(cat "$TMP/sf.out")"
    fail=$((fail + 1))
  else
    pass=$((pass + 1))
  fi
fi

refuse e3_stack_generic_fn
refuse e4_flat_tree_fold
refuse e5_sortfield_closure
refuse e5_sortfield_callback

prod_lines() {
  awk 'BEGIN{n=0} { line=$0; sub(/^[ \t]+/, "", line);
                    if (line != "" && substr(line,1,2) != "//") n++ }
       END{print n}' "$1"
}

echo "real pilots: production lines"
concrete=$(( $(prod_lines "$ROOT/experiments/pilots/real/e3_concrete_lib.sd") \
           + $(prod_lines "$ROOT/experiments/pilots/real/e3_consumer_a.sd") \
           + $(prod_lines "$ROOT/experiments/pilots/real/e3_consumer_b.sd") \
           + $(prod_lines "$ROOT/experiments/pilots/real/e3_stack_fsout_baseline.sd") ))
generic=$(( $(prod_lines "$ROOT/experiments/pilots/real/e3_generic_struct_lib.sd") \
          + $(prod_lines "$ROOT/experiments/pilots/real/e3_generic_struct_a.sd") \
          + $(prod_lines "$ROOT/experiments/pilots/real/e3_generic_struct_b.sd") \
          + $(prod_lines "$ROOT/experiments/pilots/real/e3_stack_generic_struct.sd") ))
printf '  E3 concrete StackInt+StackFs, two modules   %3d\n' "$concrete"
printf '  E3 pub struct Stack[T], two modules         %3d\n' "$generic"
printf '  E3 reduction                                %3d%%\n' "$(( ((concrete - generic) * 100 + concrete / 2) / concrete ))"
printf '  E4 flat_tree preorder+subtree_size          %3d\n' \
  "$(awk '/^pub fn flat_tree_preorder/{f=1} f&&/^pub fn flat_tree_clear/{f=0} f{ line=$0; sub(/^[ \t]+/, "", line); if (line != "" && substr(line,1,2) != "//") n++ } END{print n}' "$ROOT/../seed-libs/flat_tree/src/flat_tree.sd")"
printf '  E5 sortfield sf_key+sf_sort                 %3d\n' \
  "$(awk '/^pub fn sf_key/{f=1} /^pub fn sf_count/{f=0} f{ line=$0; sub(/^[ \t]+/, "", line); if (line != "" && substr(line,1,2) != "//") n++ } END{print n}' "$ROOT/../seed-libs/sortfield.sd")"

if [ "$fail" -ne 0 ]; then
  echo "real pilots: pass=$pass skip=$skip fail=$fail"
  exit 1
fi
echo "real pilots: ok ($pass cases, $skip skipped; target forms refused as recorded)"
