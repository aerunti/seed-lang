#!/usr/bin/env bash
# Executa os 22 casos de aceitação de spec/cases contra um binário.
# Uso: harness/run_all.sh <binário>
set -u

if [ $# -ne 1 ]; then
  echo "usage: run_all.sh <binary>" >&2
  exit 2
fi

HERE=$(cd "$(dirname "$0")" && pwd)
CASES=$(cd "$HERE/../spec/cases" && pwd)
BIN=$1
pass=0
fail=0
for case_dir in "$CASES"/*/; do
  if bash "$HERE/run_case.sh" "$BIN" "$case_dir"; then
    pass=$((pass + 1))
  else
    fail=$((fail + 1))
  fi
done
echo "== $pass passed, $fail failed =="
[ "$fail" -eq 0 ]
