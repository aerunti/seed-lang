#!/usr/bin/env bash
# Self-contained regression tests for logstats.
# Run from anywhere: bash tests/run_tests.sh
set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
BIN=${BIN:-$ROOT/logstats}
TMP=$(mktemp -d)
WORK=$TMP/work
mkdir -p "$WORK"
trap 'rm -rf "$TMP"' EXIT

PASS=0
FAIL=0

record() {
    if [ "$1" -eq 1 ]; then
        PASS=$((PASS + 1))
        printf 'ok   %s\n' "$2"
    else
        FAIL=$((FAIL + 1))
        printf 'FAIL %s\n' "$2"
    fi
}

# check <name> <expected-code> <expected-stdout-file> [args...]
check() {
    name=$1
    want_code=$2
    want_out=$3
    shift 3
    ( cd "$WORK" && "$BIN" "$@" ) >"$TMP/out" 2>"$TMP/err"
    code=$?
    ok=1
    [ "$code" -eq "$want_code" ] || ok=0
    cmp -s "$want_out" "$TMP/out" || ok=0
    if [ "$want_code" -eq 0 ]; then
        if [ -s "$TMP/err" ]; then ok=0; fi
    else
        if ! head -c 6 "$TMP/err" | grep -q '^error:'; then ok=0; fi
    fi
    if [ "$ok" -ne 1 ]; then
        printf '  expected code %s, got %s\n' "$want_code" "$code" >&2
        diff -u "$want_out" "$TMP/out" >&2 || true
        printf '  stderr: ' >&2
        sed -n '1,3p' "$TMP/err" >&2
    fi
    record "$ok" "$name"
}

check_help() {
    name=$1
    flag=$2
    ( cd "$WORK" && "$BIN" "$flag" ) >"$TMP/out" 2>"$TMP/err"
    code=$?
    ok=1
    [ "$code" -eq 0 ] || ok=0
    if [ -s "$TMP/err" ]; then ok=0; fi
    first=$(head -n 1 "$TMP/out")
    case "$first" in
        usage:*) ;;
        *) ok=0 ;;
    esac
    record "$ok" "$name"
}

empty=$TMP/empty
: >"$empty"

# ---------------------------------------------------------------- fixtures
printf '%s\n' \
    '2026-01-01 10:00:00 INFO starting' \
    '2026-01-01 10:00:01 INFO starting' \
    '2026-01-01 10:00:02 WARN slow' \
    '2026-01-01 10:00:03 BAD nope' >"$WORK/example.log"

printf 'total=4\nvalid=3\nmalformed=1\nlevel=INFO count=2\n2\tstarting\nlevel=WARN count=1\n1\tslow\n' >"$TMP/exp_agg"

# ---------------------------------------------------------- 1. aggregation
check aggregation 0 "$TMP/exp_agg" --file example.log

# ------------------------------------------------------ 2. tie ordering
printf '%s\n' \
    '2026-01-01 10:00:00 INFO same' \
    '2026-01-01 10:00:01 INFO same' \
    '2026-01-01 10:00:02 INFO beta' \
    '2026-01-01 10:00:03 INFO alpha' >"$WORK/tie.log"
printf 'total=4\nvalid=4\nmalformed=0\nlevel=INFO count=4\n2\tsame\n1\talpha\n1\tbeta\n' >"$TMP/exp_tie"
check tie_ordering 0 "$TMP/exp_tie" --file tie.log

# ------------------------------------------------------ 3. malformed lines
printf '%s\n' \
    ' 2026-01-01 10:00:00 INFO leading-space' \
    '2026-01-01 10:00:00  INFO double-space' \
    '2026-01-01 10:00:00 info lowercase' \
    '2026-13-99 99:99:99 INFO okay-date' \
    '2026-01-01 10:00:00 INFO' \
    '' >"$WORK/malformed.log"
printf 'total=6\nvalid=2\nmalformed=4\nlevel=INFO count=2\n1\t\n1\tokay-date\n' >"$TMP/exp_mal"
check malformed_lines 0 "$TMP/exp_mal" --file malformed.log

# ------------------------------------------------------------ 4. empty file
printf 'total=0\nvalid=0\nmalformed=0\n' >"$TMP/exp_empty"
: >"$WORK/empty.log"
check empty_file 0 "$TMP/exp_empty" --file empty.log

# -------------------------------------------------------- 5. level filter
printf 'total=4\nvalid=3\nmalformed=1\nlevel=ERROR count=0\n' >"$TMP/exp_lvl0"
check level_filter_zero 0 "$TMP/exp_lvl0" --file example.log --level ERROR
printf 'total=4\nvalid=3\nmalformed=1\nlevel=INFO count=2\n2\tstarting\n' >"$TMP/exp_lvl1"
check level_filter_info 0 "$TMP/exp_lvl1" --file example.log --level INFO

# ------------------------------------------- 6. top larger than messages
printf '%s\n' \
    '2026-01-01 10:00:00 INFO only' \
    '2026-01-01 10:00:01 INFO other' >"$WORK/two.log"
printf 'total=2\nvalid=2\nmalformed=0\nlevel=INFO count=2\n1\tonly\n1\tother\n' >"$TMP/exp_top"
check top_larger_than_messages 0 "$TMP/exp_top" --file two.log --top 100

# ------------------------------------------------- 7. nonexistent file
check nonexistent_file 1 "$empty" --file does-not-exist.log

# -------------------------------------------------- 8. usage errors
check usage_no_args 2 "$empty"
check usage_unknown_flag 2 "$empty" --bogus x
check usage_bad_level 2 "$empty" --file example.log --level info
check usage_duplicate_file 2 "$empty" --file example.log --file example.log
check usage_top_zero 2 "$empty" --file example.log --top 0
check usage_top_too_big 2 "$empty" --file example.log --top 1000001
check usage_top_nonnumeric 2 "$empty" --file example.log --top abc
check usage_missing_value 2 "$empty" --file
check usage_help_with_others 2 "$empty" --help --file example.log

# ------------------------------------------------------------ 9. help
check_help help_long --help
check_help help_short -h

# ------------------------------------- 10. CRLF, no final LF, empty msg
# Two empty messages (one via trailing space + CRLF, one at EOF) aggregate.
printf '2026-01-01 10:00:00 INFO hi\r\n2026-01-01 10:00:01 INFO \r\n2026-01-01 10:00:02 INFO' >"$WORK/crlf.log"
printf 'total=3\nvalid=3\nmalformed=0\nlevel=INFO count=3\n2\t\n1\thi\n' >"$TMP/exp_crlf"
check crlf_and_unterminated 0 "$TMP/exp_crlf" --file crlf.log

# A CR at EOF has no following LF, so it stays part of the message bytes.
printf '2026-01-01 10:00:00 INFO x\r' >"$WORK/lonecr.log"
printf 'total=1\nvalid=1\nmalformed=0\nlevel=INFO count=1\n1\tx\r\n' >"$TMP/exp_lonecr"
check lone_cr_at_eof 0 "$TMP/exp_lonecr" --file lonecr.log

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
