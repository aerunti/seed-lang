#!/usr/bin/env bash
# Check the scalar frameless path and its defined recursion failure.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
COMPILER="${1:?usage: bash tests/frameless.sh /path/to/seedc}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

"$COMPILER" "$ROOT/tests/frameless.sd" "$TMP/program"
chmod +x "$TMP/program"
"$TMP/program" > "$TMP/output"
cmp "$ROOT/tests/frameless.expected" "$TMP/output"

"$COMPILER" "$ROOT/tests/negative/stack_overflow.sd" "$TMP/overflow"
chmod +x "$TMP/overflow"
status=0
timeout 10 "$TMP/overflow" > "$TMP/stdout" 2> "$TMP/stderr" || status=$?
test "$status" -eq 1
grep -q 'seedc: stack overflow' "$TMP/stderr"
echo 'frameless: ok'
