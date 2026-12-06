#!/usr/bin/env bash
# Regression test for tools/seed/seed_test.sd: simple tests, case tests, TAP output,
# filtering and the failure path. The project is created in a temporary
# directory; nothing is written to the checkout.
set -u
set -o pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
SEEDC="${SEEDC:-$ROOT/.build/seedc}"
RUNNER="${SEED_APP:-$ROOT/.build/seed_test}"
TARGET=""
[ "$(uname -s)" = "Darwin" ] && TARGET="macos-arm64"
[ -x "$SEEDC" ] || { echo "seed_test_runner: compiler not found: $SEEDC" >&2; exit 1; }
if [ ! -x "$RUNNER" ]; then
  "$SEEDC" "$ROOT/tools/seed/seed_test.sd" "$RUNNER" $TARGET \
    || { echo "seed_test_runner: cannot compile the runner" >&2; exit 1; }
  chmod +x "$RUNNER"
  if [ -n "$TARGET" ] && command -v codesign >/dev/null 2>&1; then
    codesign --force --sign - "$RUNNER" >/dev/null 2>&1 || true
  fi
fi

TMP=$(mktemp -d "${TMPDIR:-/tmp}/seed-test-runner.XXXXXXXX")
trap 'rm -rf -- "$TMP"' EXIT

mk_project() {
  local dir="$1"
  mkdir -p "$dir/src" "$dir/tests"
  printf '[package]\nname = "runnerproj"\nversion = "0.1.0"\n' > "$dir/seed.toml"
  printf 'fn main() { print("hello"); }\n' > "$dir/src/main.sd"
}

PASS="$TMP/pass"
mk_project "$PASS"
printf 'fn main() { print("smoke"); }\n' > "$PASS/tests/smoke.sd"
mkdir -p "$PASS/tests/case"
printf 'fn main() { print(len(args())); }\n' > "$PASS/tests/case/test.sd"
printf '%s\n' one two > "$PASS/tests/case/args"
printf '2\n' > "$PASS/tests/case/expected.stdout"

out=$("$RUNNER" --project "$PASS" --seedc "$SEEDC" --format tap 2>/dev/null)
rc=$?
[ "$rc" -eq 0 ] || { echo "seed_test_runner: passing project exited $rc" >&2; echo "$out" >&2; exit 1; }
printf '%s\n' "$out" | grep -q '^ok 1 - tests/smoke.sd$' || { echo "seed_test_runner: missing simple ok" >&2; exit 1; }
printf '%s\n' "$out" | grep -q '^ok 2 - tests/case/$' || { echo "seed_test_runner: missing case ok" >&2; exit 1; }
printf '%s\n' "$out" | grep -q '^# fail 0$' || { echo "seed_test_runner: wrong summary" >&2; exit 1; }

list=$("$RUNNER" --project "$PASS" --seedc "$SEEDC" --list)
[ "$list" = "$(printf 'smoke\ncase')" ] || { echo "seed_test_runner: list mismatch: [$list]" >&2; exit 1; }

filtered=$("$RUNNER" --project "$PASS" --seedc "$SEEDC" --format tap --filter '^case$' 2>/dev/null)
printf '%s\n' "$filtered" | grep -q '^1\.\.1$' || { echo "seed_test_runner: filter plan mismatch" >&2; exit 1; }
printf '%s\n' "$filtered" | grep -q '^ok 1 - tests/case/$' || { echo "seed_test_runner: filter output mismatch" >&2; exit 1; }

# A symlinked test is refused, as the project runner did before.
ln -s "$PASS/tests/smoke.sd" "$PASS/tests/link.sd"
"$RUNNER" --project "$PASS" --seedc "$SEEDC" --list >/dev/null 2>&1
rc=$?
[ "$rc" -eq 2 ] || { echo "seed_test_runner: symlinked test exited $rc, want 2" >&2; exit 1; }
rm -f "$PASS/tests/link.sd"

# A timeout is reported as a failure when timeout(1) is available.
if command -v timeout >/dev/null 2>&1; then
  mkdir -p "$PASS/tests/slow"
  printf 'fn main() { sleep_ms(2000); print("late"); }\n' > "$PASS/tests/slow/test.sd"
  printf 'late\n' > "$PASS/tests/slow/expected.stdout"
  out=$("$RUNNER" --project "$PASS" --seedc "$SEEDC" --format tap --filter '^slow$' --timeout 1 2>/dev/null)
  rc=$?
  [ "$rc" -eq 1 ] || { echo "seed_test_runner: timeout exited $rc, want 1" >&2; exit 1; }
  printf '%s\n' "$out" | grep -q 'timeout' || { echo "seed_test_runner: timeout reason missing" >&2; exit 1; }
  rm -rf "$PASS/tests/slow"
fi

FAILP="$TMP/fail"
mk_project "$FAILP"
mkdir -p "$FAILP/tests/bad"
printf 'fn main() { print("no"); }\n' > "$FAILP/tests/bad/test.sd"
printf 'yes\n' > "$FAILP/tests/bad/expected.stdout"

out=$("$RUNNER" --project "$FAILP" --seedc "$SEEDC" --format tap 2>/dev/null)
rc=$?
[ "$rc" -eq 1 ] || { echo "seed_test_runner: failing project exited $rc" >&2; echo "$out" >&2; exit 1; }
printf '%s\n' "$out" | grep -q '^not ok 1 - tests/bad/$' || { echo "seed_test_runner: missing not ok" >&2; exit 1; }
printf '%s\n' "$out" | grep -q 'stdout differs' || { echo "seed_test_runner: missing diff reason" >&2; exit 1; }

echo "seed test runner: ok"
