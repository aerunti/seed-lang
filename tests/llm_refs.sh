#!/usr/bin/env bash
# The task corpus of the LLM baseline must stay honest: every reference program
# in tests/llm/tasks/*/ref.sd has to compile and run, and the ones that write a
# file have to write it. No network, no key — this half is a normal gate.
set -u
set -o pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CC="${CC:-cc}"
cd "$ROOT" || exit 1
TMP="$(mktemp -d)" || exit 1
trap 'rm -rf "$TMP"' EXIT

"$CC" -std=c11 -O2 -I bootstrap bootstrap/*.c -o "$TMP/seed0" 2>"$TMP/s0.err" || {
  echo "llm-refs: FAIL — stage-0 build failed" >&2; sed 's/^/  /' "$TMP/s0.err" >&2; exit 1; }
timeout 600 "$TMP/seed0" compiler/seedc.sd -- compiler/seedc.sd "$TMP/seedc" \
  2>"$TMP/self.err" || {
  echo "llm-refs: FAIL — seedc did not build" >&2; sed 's/^/  /' "$TMP/self.err" >&2; exit 1; }
chmod +x "$TMP/seedc"

fail=0
n=0
for d in tests/llm/tasks/*/; do
  task=$(basename "$d")
  n=$((n + 1))
  if ! "$TMP/seedc" "$d/ref.sd" "$TMP/$task.bin" >/dev/null 2>"$TMP/$task.err"; then
    echo "llm-refs: FAIL — $task/ref.sd does not compile" >&2
    sed 's/^/  /' "$TMP/$task.err" >&2
    fail=1
    continue
  fi
  chmod +x "$TMP/$task.bin"
  run="$TMP/$task.run"; mkdir -p "$run"
  for f in "$d"/*; do b=$(basename "$f"); case "$b" in ref.sd|prompt.txt) continue;; esac
    cp "$f" "$run/"; done
  if ! ( cd "$run" && timeout 10 "$TMP/$task.bin" >stdout.txt 2>stderr.txt ); then
    echo "llm-refs: FAIL — $task/ref.sd exited non-zero" >&2
    sed 's/^/  /' "$run/stderr.txt" >&2
    fail=1
    continue
  fi
  # A reference must produce something: stdout, or a file it created.
  if [ ! -s "$run/stdout.txt" ] && [ ! -e "$run/out.txt" ]; then
    echo "llm-refs: FAIL — $task/ref.sd produced nothing" >&2
    fail=1
  fi
done
[ "$n" -gt 0 ] || { echo "llm-refs: FAIL — no task directories" >&2; exit 1; }
[ "$fail" -eq 0 ] || { echo "llm-refs: FAIL" >&2; exit 1; }
echo "llm-refs: ok ($n reference programs compile and run)"
