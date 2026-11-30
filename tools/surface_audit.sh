#!/usr/bin/env bash
# Surface audit: who consumes each target ABI name?
#
# The language budget (spec/surface.txt) is checked by concept_budget.sh and
# surface_coverage.sh. This gate looks at the other half: the names in
# spec/target-abi.txt. A target name with no library and no test is dead
# surface; a test-only name is a candidate to delete or to move into a real
# consumer before the std/ modules land.
#
# Default mode reports and fails only on a structural error (a name in both
# files, or a malformed target line). --strict also fails on UNUSED.
set -u
set -o pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LIBS="${SEED_LIBS:-$ROOT/../seed-libs}"
if [ -z "${SEED_LIBS:-}" ] && [ ! -d "$LIBS" ] && [ -d "$ROOT/../libs" ]; then
  LIBS="$ROOT/../libs"
fi
TARGET="${SEED_TARGET_ABI:-$ROOT/spec/target-abi.txt}"
SURFACE="${SEED_SURFACE:-$ROOT/spec/surface.txt}"
STRICT="${SEED_AUDIT_STRICT:-0}"
[ "${1:-}" = "--strict" ] && STRICT=1

[ -f "$TARGET" ] || { echo "surface-audit: no $TARGET" >&2; exit 1; }
[ -f "$SURFACE" ] || { echo "surface-audit: no $SURFACE" >&2; exit 1; }

names=$(sed -n 's/^std\.[a-z]* //p' "$TARGET" | sort -u)
[ -n "$names" ] || { echo "surface-audit: target list is empty (extractor broke)" >&2; exit 1; }

language=$(sed -n 's/^[a-z_]* //p' "$SURFACE" | sort -u)
cross=$(comm -12 <(printf '%s\n' "$names") <(printf '%s\n' "$language"))
if [ -n "$cross" ]; then
  echo "surface-audit: FAIL - name(s) in both language and target ABI:" >&2
  printf '  %s\n' $cross >&2
  exit 1
fi

# Count a name in a tree, excluding .git and build artifacts.
count_in() { # count_in ROOT NAME
  local root=$1 name=$2 n
  [ -d "$root" ] || { echo 0; return; }
  n=$(grep -rIl --include='*.sd' --include='*.sh' \
        -E "(^|[^A-Za-z0-9_])${name}\\(" "$root" 2>/dev/null \
        | grep -v '/\.git/' | wc -l)
  echo "$n"
}

printf '%-34s %8s %8s  %s\n' name libs tests status
unused=0
test_only=0
for name in $names; do
  if [ -d "$LIBS" ]; then
    libs=$(grep -rIl --include='*.sd' -E "(^|[^A-Za-z0-9_])${name}\\(" "$LIBS" 2>/dev/null \
      | grep -v '/\.git/' | grep -v '/tests/' | wc -l)
    tests=$(grep -rIl --include='*.sd' -E "(^|[^A-Za-z0-9_])${name}\\(" "$LIBS" 2>/dev/null \
      | grep '/tests/' | wc -l)
  else
    libs=0
    tests=0
  fi
  tests=$((tests + $(count_in "$ROOT/examples" "$name")))
  tests=$((tests + $(count_in "$ROOT/tests" "$name")))
  status=ok
  if [ "$libs" -eq 0 ] && [ "$tests" -eq 0 ]; then
    status=UNUSED; unused=$((unused + 1))
  elif [ "$libs" -eq 0 ]; then
    status=TEST-ONLY; test_only=$((test_only + 1))
  fi
  printf '%-34s %8s %8s  %s\n' "$name" "$libs" "$tests" "$status"
done

echo "surface-audit: $unused unused, $test_only test-only, $(printf '%s\n' "$names" | wc -l) target names"
if [ "$STRICT" = "1" ] && [ "$unused" -ne 0 ]; then
  echo "surface-audit: FAIL (strict) - delete or consume the UNUSED names above" >&2
  exit 1
fi
echo "surface-audit: ok (run --strict to fail on UNUSED)"
