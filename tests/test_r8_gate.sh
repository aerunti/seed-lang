#!/usr/bin/env bash
# A positive case failing under the goldens oracle cannot approve the gate.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
if ! TMP="$(mktemp -d)"; then
  echo "r8-control: failed to create temporary directory" >&2
  exit 1
fi
trap 'rm -rf "$TMP"' EXIT
if R8_CORPUS=gate_failure bash "$ROOT/experiments/r8/run.sh" >"$TMP/out" 2>&1; then
  echo "r8-control: gate accepted a common failure" >&2
  exit 1
fi
if ! grep -Fq 'FAIL gate_failure: positive case failed (binary=1)' "$TMP/out"; then
  cat "$TMP/out" >&2
  echo "r8-control: failed for a reason different from the control" >&2
  exit 1
fi
echo "r8-control: ok"
