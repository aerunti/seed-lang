#!/usr/bin/env bash
# Executa um caso de aceitação contra um binário.
# Uso: run_case.sh <binário> <diretório-do-caso>
set -u

if [ $# -ne 2 ]; then
  echo "usage: run_case.sh <binary> <case-dir>" >&2
  exit 2
fi

BIN=$(readlink -f "$1")
CASE="$2"
NAME=$(basename "$CASE")
MODE=$(cat "$CASE/mode" 2>/dev/null || echo stdout)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

cp -a "$CASE"/. "$TMP"/
rm -f "$TMP/mode" "$TMP/args" "$TMP/expected.stdout" "$TMP/expected.stderr" "$TMP/expected.code"

ARGS=()
if [ -f "$CASE/args" ]; then
  mapfile -t ARGS < "$CASE/args"
fi

( cd "$TMP" && "$BIN" "${ARGS[@]}" >"$TMP/.stdout" 2>"$TMP/.stderr" )
RC=$?

fail() {
  echo "FAIL $NAME: $1"
  if [ -f "$TMP/.stdout" ]; then
    echo "--- stdout (got) ---"; sed -n '1,20p' "$TMP/.stdout"
  fi
  if [ -f "$TMP/.stderr" ]; then
    echo "--- stderr (got) ---"; sed -n '1,10p' "$TMP/.stderr"
  fi
  if [ -f "$CASE/expected.stdout" ]; then
    echo "--- stdout (expected) ---"; sed -n '1,20p' "$CASE/expected.stdout"
  fi
  echo "--- exit: got=$RC want=$(cat "$CASE/expected.code" 2>/dev/null || echo '?') ---"
  exit 1
}

case "$MODE" in
  stdout|ok)
    [ "$RC" -eq 0 ] || fail "expected exit 0"
    [ -f "$CASE/expected.stdout" ] || fail "missing expected.stdout"
    cmp -s "$CASE/expected.stdout" "$TMP/.stdout" || fail "stdout differs"
    [ -s "$TMP/.stderr" ] && fail "stderr must be empty"
    ;;
  usage)
    [ "$RC" -eq 2 ] || fail "expected exit 2"
    [ -s "$TMP/.stdout" ] && fail "stdout must be empty"
    [ -s "$TMP/.stderr" ] || fail "stderr must be non-empty"
    ;;
  ioerr)
    [ "$RC" -eq 1 ] || fail "expected exit 1"
    [ -s "$TMP/.stdout" ] && fail "stdout must be empty"
    [ -s "$TMP/.stderr" ] || fail "stderr must be non-empty"
    ;;
  help)
    [ "$RC" -eq 0 ] || fail "expected exit 0"
    [ -s "$TMP/.stderr" ] && fail "stderr must be empty"
    head -n 1 "$TMP/.stdout" | grep -q '^usage:' || fail "stdout must start with usage:"
    ;;
  *)
    fail "unknown mode '$MODE'"
    ;;
esac

echo "PASS $NAME"
