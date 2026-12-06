#!/usr/bin/env bash
# Self-tests for logstats. Run from anywhere: bash tests/run_tests.sh
set -u

cd "$(dirname "$0")/.."

if [ ! -x ./logstats ]; then
  BUILD_CLEAN=1 bash build.sh || exit 1
fi

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
pass=0
fail=0

ok()   { pass=$((pass + 1)); }
bad()  { fail=$((fail + 1)); echo "FAIL: $1"; [ -f "$tmp/got.err" ] && sed 's/^/  stderr: /' "$tmp/got.err"; }

# Runs logstats with the given arguments and compares stdout to an expected
# file, requiring exit 0 and an empty stderr.
expect_stdout() {
  local name="$1" exp="$2"; shift 2
  ./logstats "$@" > "$tmp/got.out" 2> "$tmp/got.err"
  local rc=$?
  if [ "$rc" -ne 0 ] || [ -s "$tmp/got.err" ] || ! cmp -s "$tmp/got.out" "$exp"; then
    bad "$name (exit $rc)"
    diff -u "$exp" "$tmp/got.out" 2>/dev/null | sed 's/^/  /'
  else
    ok
  fi
}

# Requires a non-zero exit code, empty stdout and non-empty stderr.
expect_error() {
  local name="$1" want="$2"; shift 2
  ./logstats "$@" > "$tmp/got.out" 2> "$tmp/got.err"
  local rc=$?
  if [ "$rc" -ne "$want" ] || [ -s "$tmp/got.out" ] || [ ! -s "$tmp/got.err" ]; then
    bad "$name (exit $rc, wanted $want)"
  else
    ok
  fi
}

# --- fixtures ---------------------------------------------------------------

printf '2026-01-01 10:00:00 INFO starting\n2026-01-01 10:00:01 INFO starting\n2026-01-01 10:00:02 WARN slow\n2026-01-01 10:00:03 BAD nope\n' > "$tmp/basic.log"
printf 'total=4\nvalid=3\nmalformed=1\nlevel=INFO count=2\n2\tstarting\nlevel=WARN count=1\n1\tslow\n' > "$tmp/exp_basic"
expect_stdout "aggregation" "$tmp/exp_basic" --file "$tmp/basic.log"

# Ties are broken by message in increasing byte order.
printf '2026-01-01 10:00:00 INFO bravo\n2026-01-01 10:00:01 INFO alpha\n2026-01-01 10:00:02 INFO charlie\n' > "$tmp/ties.log"
printf 'total=3\nvalid=3\nmalformed=0\nlevel=INFO count=3\n1\talpha\n1\tbravo\n1\tcharlie\n' > "$tmp/exp_ties"
expect_stdout "tie order" "$tmp/exp_ties" --file "$tmp/ties.log"

# malformed: leading space, double space, lowercase, short timestamp, blank.
printf ' 2026-01-01 10:00:00 INFO x\n2026-01-01 10:00:00  INFO x\n2026-01-01 10:00:00 info x\n2026-01-01 10:00:0 INFO x\n\n2026-01-01 10:00:00 INFOBAD x\n2026-01-01 10:00:00 INFO ok\n' > "$tmp/bad.log"
printf 'total=7\nvalid=1\nmalformed=6\nlevel=INFO count=1\n1\tok\n' > "$tmp/exp_bad"
expect_stdout "malformed lines" "$tmp/exp_bad" --file "$tmp/bad.log"

# Empty file: three lines, no level blocks.
: > "$tmp/empty.log"
printf 'total=0\nvalid=0\nmalformed=0\n' > "$tmp/exp_empty"
expect_stdout "empty file" "$tmp/exp_empty" --file "$tmp/empty.log"

# Filter prints only the selected block, even when its count is zero.
printf '2026-01-01 10:00:00 INFO a\n2026-01-01 10:00:01 INFO b\n' > "$tmp/two.log"
printf 'total=2\nvalid=2\nmalformed=0\nlevel=WARN count=0\n' > "$tmp/exp_warn0"
expect_stdout "filter absent level" "$tmp/exp_warn0" --file "$tmp/two.log" --level WARN

printf 'total=2\nvalid=2\nmalformed=0\nlevel=INFO count=2\n1\ta\n1\tb\n' > "$tmp/exp_info"
expect_stdout "filter present level" "$tmp/exp_info" --file "$tmp/two.log" --level INFO

# --top larger than the number of distinct messages prints them all.
expect_stdout "top larger than messages" "$tmp/exp_info" --file "$tmp/two.log" --top 100

# --top smaller truncates after the first (tie broken by bytes).
printf 'total=2\nvalid=2\nmalformed=0\nlevel=INFO count=2\n1\ta\n' > "$tmp/exp_top1"
expect_stdout "top smaller" "$tmp/exp_top1" --file "$tmp/two.log" --top 1

# CRLF is normalised; a final CR without LF is not stripped.
printf '2026-01-01 10:00:00 INFO crlf\r\n2026-01-01 10:00:01 WARN done\r\n' > "$tmp/crlf.log"
printf 'total=2\nvalid=2\nmalformed=0\nlevel=INFO count=1\n1\tcrlf\nlevel=WARN count=1\n1\tdone\n' > "$tmp/exp_crlf"
expect_stdout "crlf" "$tmp/exp_crlf" --file "$tmp/crlf.log"

# No final newline: last line still counts.
printf '2026-01-01 10:00:00 ERROR boom' > "$tmp/noeol.log"
printf 'total=1\nvalid=1\nmalformed=0\nlevel=ERROR count=1\n1\tboom\n' > "$tmp/exp_noeol"
expect_stdout "no final newline" "$tmp/exp_noeol" --file "$tmp/noeol.log"

# Empty message (level followed by a space and nothing else).
printf '2026-01-01 10:00:00 INFO \n2026-01-01 10:00:01 INFO\n' > "$tmp/emptymsg.log"
printf 'total=2\nvalid=2\nmalformed=0\nlevel=INFO count=2\n2\t\n' > "$tmp/exp_emptymsg"
expect_stdout "empty message" "$tmp/exp_emptymsg" --file "$tmp/emptymsg.log"

# --- error paths ------------------------------------------------------------

expect_error "missing file" 1 --file "$tmp/does-not-exist.log"
expect_error "no arguments" 2
expect_error "bad top zero" 2 --file "$tmp/two.log" --top 0
expect_error "bad top text" 2 --file "$tmp/two.log" --top abc
expect_error "unknown flag" 2 --file "$tmp/two.log" --wat
expect_error "bad level" 2 --file "$tmp/two.log" --level info
expect_error "duplicate top" 2 --file "$tmp/two.log" --top 1 --top 2

# Help must be alone and start with "usage:".
./logstats --help > "$tmp/got.out" 2> "$tmp/got.err"
rc=$?
if [ "$rc" -eq 0 ] && [ ! -s "$tmp/got.err" ] && [ "$(head -c 6 "$tmp/got.out")" = "usage:" ]; then
  ok
else
  bad "help (exit $rc)"
fi

echo "== $pass passed, $fail failed =="
[ "$fail" -eq 0 ]
