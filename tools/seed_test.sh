#!/usr/bin/env bash
# seed_test.sh — test runner for Seed projects.
#
# Conventions (see docs/TESTING.md):
#   tests/name.sd              simple test: compiles, runs, exit 0 = pass
#   tests/name/test.sd         case test: stdout/stderr/exit compared with the
#                              files next to it (args, mode, expected.*)
#
# Usage:
#   seed_test.sh [PROJECT] [--seedc PATH] [--filter REGEX] [--list]
#                [--format tap|plain] [--timeout SECONDS] [--keep]
#
# Exit status: 0 all pass, 1 at least one failed, 2 usage/configuration error.
set -u
set -o pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
PROJECT="."
SEEDC="${SEEDC:-}"
FILTER=""
LIST=0
FORMAT="tap"
TIMEOUT=120
KEEP=0

usage() {
  local status="${1:-2}"
  cat >&2 <<'EOF'
usage: seed_test.sh [PROJECT] [options]
  --seedc PATH        compiler (default: ../.build/seedc or $SEEDC)
  --filter REGEX      run only tests whose name matches
  --list              list selected tests and exit
  --format tap|plain  output format (default: tap)
  --timeout SECONDS   per-test timeout (default: 120)
  --keep              keep the temporary directory
  -h, --help          this help
EOF
  exit "$status"
}

die() { printf 'seed_test: %s\n' "$*" >&2; exit 2; }

while [ $# -gt 0 ]; do
  case "$1" in
    --project)
      [ $# -ge 2 ] || usage
      PROJECT=$2; shift 2 ;;
    --seedc)
      [ $# -ge 2 ] || usage
      SEEDC=$2; shift 2 ;;
    --filter)
      [ $# -ge 2 ] || usage
      FILTER=$2; shift 2 ;;
    --list)
      LIST=1; shift ;;
    --format)
      [ $# -ge 2 ] || usage
      FORMAT=$2; shift 2 ;;
    --timeout)
      [ $# -ge 2 ] || usage
      TIMEOUT=$2; shift 2 ;;
    --keep)
      KEEP=1; shift ;;
    -h|--help)
      usage 0 ;;
    -*)
      printf 'seed_test: unknown option %s\n' "$1" >&2; usage ;;
    *)
      [ "$PROJECT" = "." ] || { printf 'seed_test: unexpected argument %s\n' "$1" >&2; usage; }
      PROJECT=$1; shift ;;
  esac
done

case "$FORMAT" in tap|plain) ;; *) die "invalid --format: $FORMAT" ;; esac
case "$TIMEOUT" in ''|*[!0-9]*) die "invalid --timeout: $TIMEOUT" ;; esac
[ "$TIMEOUT" -gt 0 ] || die "invalid --timeout: $TIMEOUT"

PROJECT=$(cd "$PROJECT" 2>/dev/null && pwd -P) || die "project not found: $PROJECT"
[ -d "$PROJECT/tests" ] || die "no tests/ directory in $PROJECT"

if [ -z "$SEEDC" ]; then
  for candidate in "$HERE/../.build/seedc" "$HERE/../compiler/seedc-native"; do
    if [ -x "$candidate" ]; then SEEDC=$candidate; break; fi
  done
fi
[ -n "$SEEDC" ] && [ -x "$SEEDC" ] || die "compiler not found; pass --seedc or set SEEDC"

if [ -n "$FILTER" ]; then
  printf '' | grep -E "$FILTER" >/dev/null 2>&1
  rc=$?
  [ "$rc" -eq 0 ] || [ "$rc" -eq 1 ] || die "invalid --filter regex: $FILTER"
fi

run_timeout() {
  if command -v timeout >/dev/null 2>&1; then
    timeout "$TIMEOUT" "$@"
  else
    "$@"
  fi
}

TMP=$(mktemp -d "${TMPDIR:-/tmp}/seed-test.XXXXXXXX") || die "cannot create temporary directory"
cleanup() {
  if [ "$KEEP" -eq 1 ]; then
    printf 'seed_test: kept %s\n' "$TMP" >&2
  else
    rm -rf -- "$TMP"
  fi
}
trap cleanup EXIT

KIND=()
NAME=()
SRC=()

add_test() {
  local kind="$1" name="$2" src="$3"
  if [ -n "$FILTER" ] && ! printf '%s\n' "$name" | grep -Eq "$FILTER"; then
    return 0
  fi
  KIND[${#KIND[@]}]="$kind"
  NAME[${#NAME[@]}]="$name"
  SRC[${#SRC[@]}]="$src"
}

for file in "$PROJECT"/tests/*.sd; do
  [ -e "$file" ] || continue
  [ ! -L "$file" ] || die "test symlinks are not allowed: $file"
  base=$(basename "$file" .sd)
  add_test simple "$base" "$file"
done
for dir in "$PROJECT"/tests/*/; do
  [ -d "$dir" ] || continue
  [ ! -L "$dir" ] || die "test symlinks are not allowed: $dir"
  [ -f "$dir/test.sd" ] || continue
  base=$(basename "$dir")
  add_test case "$base" "$dir"
done

TOTAL=${#NAME[@]}
if [ "$LIST" -eq 1 ]; then
  i=0
  while [ "$i" -lt "$TOTAL" ]; do
    printf '%s\n' "${NAME[$i]}"
    i=$((i + 1))
  done
  exit 0
fi

PASS=0
FAIL=0
INDEX=0

tap_diag() {
  printf '# %s\n' "$1"
}

# Prints the first lines of a file, prefixed for TAP or plain output.
show_file() {
  local label="$1" file="$2" limit="${3:-10}"
  [ -f "$file" ] || return 0
  [ -s "$file" ] || return 0
  if [ "$FORMAT" = "tap" ]; then
    printf '# %s:\n' "$label"
    sed -n "1,${limit}p" "$file" | sed 's/^/#   /'
  else
    printf '  %s:\n' "$label" >&2
    sed -n "1,${limit}p" "$file" | sed 's/^/    /' >&2
  fi
}

fail() {
  local name="$1" reason="$2" work="$3"
  FAIL=$((FAIL + 1))
  if [ "$FORMAT" = "tap" ]; then
    printf 'not ok %s - %s\n' "$INDEX" "$name"
    tap_diag "$reason"
    show_file "stdout" "$work/out"
    show_file "stderr" "$work/err"
    show_file "expected stdout" "$work/expected.stdout"
  else
    printf 'seed: test failed (%s): %s\n' "$name" "$reason" >&2
    show_file "stdout" "$work/out"
    show_file "stderr" "$work/err"
  fi
}

pass() {
  local name="$1"
  PASS=$((PASS + 1))
  if [ "$FORMAT" = "tap" ]; then
    printf 'ok %s - %s\n' "$INDEX" "$name"
  else
    printf 'seed: test ok (%s)\n' "$name"
  fi
}

compile() {
  local src="$1" bin="$2" work="$3"
  "$SEEDC" "$src" "$bin" >"$work/compile.out" 2>"$work/compile.err"
  rc=$?
  [ "$rc" -eq 0 ] && [ -s "$bin" ] || return 1
  chmod +x "$bin" 2>/dev/null || true
  return 0
}

compare_case() {
  local case_dir="$1" work="$2" rc="$3" mode want_code
  mode=$(cat "$case_dir/mode" 2>/dev/null || echo stdout)
  case "$mode" in
    stdout|ok) want_code=0 ;;
    usage) want_code=2 ;;
    ioerr) want_code=1 ;;
    help) want_code=0 ;;
    *) printf 'unknown mode %s' "$mode"; return 1 ;;
  esac
  if [ -f "$case_dir/expected.code" ]; then
    want_code=$(tr -d '[:space:]' < "$case_dir/expected.code")
  fi
  if [ "$rc" -ne "$want_code" ]; then
    printf 'exit %s, want %s' "$rc" "$want_code"; return 1
  fi
  case "$mode" in
    stdout|ok)
      if [ ! -f "$case_dir/expected.stdout" ]; then
        printf 'missing expected.stdout'; return 1
      fi
      cp "$case_dir/expected.stdout" "$work/expected.stdout"
      if ! cmp -s "$work/expected.stdout" "$work/out"; then
        printf 'stdout differs'; return 1
      fi
      if [ -s "$work/err" ]; then printf 'stderr must be empty'; return 1; fi
      ;;
    usage|ioerr)
      if [ -s "$work/out" ]; then printf 'stdout must be empty'; return 1; fi
      if [ -f "$case_dir/expected.stderr" ]; then
        if ! cmp -s "$case_dir/expected.stderr" "$work/err"; then
          printf 'stderr differs'; return 1
        fi
      else
        if [ ! -s "$work/err" ]; then printf 'stderr must be non-empty'; return 1; fi
      fi
      ;;
    help)
      if [ -s "$work/err" ]; then printf 'stderr must be empty'; return 1; fi
      if ! head -n 1 "$work/out" | grep -q '^usage:'; then
        printf 'stdout must start with usage:'; return 1
      fi
      ;;
  esac
  return 0
}

if [ "$FORMAT" = "tap" ]; then
  printf 'TAP version 13\n'
  printf '1..%s\n' "$TOTAL"
fi

i=0
while [ "$i" -lt "$TOTAL" ]; do
  INDEX=$((INDEX + 1))
  kind="${KIND[$i]}"
  name="${NAME[$i]}"
  src="${SRC[$i]}"
  work="$TMP/$INDEX"
  mkdir -p "$work"

  if [ "$kind" = "simple" ]; then
    display="tests/$name.sd"
    if ! compile "$src" "$work/test" "$work"; then
      fail "$display" "compile failed" "$work"
      i=$((i + 1)); continue
    fi
    mkdir -p "$work/run"
    ( cd "$work/run" && run_timeout "$work/test" ) >"$work/out" 2>"$work/err"
    rc=$?
    if [ "$rc" -eq 124 ]; then
      fail "$display" "timeout after ${TIMEOUT}s" "$work"
    elif [ "$rc" -ne 0 ]; then
      fail "$display" "exit $rc" "$work"
    else
      pass "$display"
    fi
  else
    display="tests/$name/"
    if ! compile "$src/test.sd" "$work/test" "$work"; then
      fail "$display" "compile failed" "$work"
      i=$((i + 1)); continue
    fi
    cp -a "$src"/. "$work/case" 2>/dev/null || { mkdir -p "$work/case"; cp -a "$src"/. "$work/case"/; }
    rm -f "$work/case/args" "$work/case/mode" "$work/case/expected.stdout" \
          "$work/case/expected.stderr" "$work/case/expected.code"
    ARGS=()
    if [ -f "$src/args" ]; then
      while IFS= read -r line || [ -n "$line" ]; do
        ARGS[${#ARGS[@]}]="$line"
      done < "$src/args"
    fi
    if [ "${#ARGS[@]}" -gt 0 ]; then
      ( cd "$work/case" && run_timeout "$work/test" "${ARGS[@]}" ) >"$work/out" 2>"$work/err"
    else
      ( cd "$work/case" && run_timeout "$work/test" ) >"$work/out" 2>"$work/err"
    fi
    rc=$?
    if [ "$rc" -eq 124 ]; then
      fail "$display" "timeout after ${TIMEOUT}s" "$work"
    elif reason=$(compare_case "$src" "$work" "$rc"); then
      pass "$display"
    else
      fail "$display" "$reason" "$work"
    fi
  fi
  i=$((i + 1))
done

if [ "$FORMAT" = "tap" ]; then
  printf '# tests %s\n' "$TOTAL"
  printf '# pass %s\n' "$PASS"
  printf '# fail %s\n' "$FAIL"
else
  if [ "$FAIL" -eq 0 ]; then
    printf 'seed: tests passed (%s)\n' "$PASS"
  else
    printf 'seed: tests failed (%s of %s)\n' "$FAIL" "$TOTAL" >&2
  fi
fi

[ "$FAIL" -eq 0 ]
