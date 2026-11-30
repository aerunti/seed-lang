#!/usr/bin/env bash
# macos_x86_64_corpus.sh - the shared 293-case corpus on the x86-64 Mach-O.
#
# Same case list, goldens, refusals and runtime errors as the Linux gate; the
# runner builds every case with the compiler-owned x86-64 writer and runs it
# natively on Intel or through Rosetta 2 on Apple Silicon. Four cases that use
# bytes-returning tasks or parallel for are reported as documented skips by the
# runner (see PORT_MACOS_ARM64.md).
set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT" || exit 1

if [ "$(uname -s)" != "Darwin" ]; then
  echo "macos-x86-64-corpus: skipped (requires macOS)"
  exit 0
fi
if [ "$(uname -m)" = "arm64" ]; then
  if ! arch -x86_64 /usr/bin/true >/dev/null 2>&1; then
    echo "macos-x86-64-corpus: skipped (requires Rosetta 2 on Apple Silicon)"
    exit 0
  fi
fi
command -v file >/dev/null 2>&1 || {
  echo "macos-x86-64-corpus: file is required" >&2
  exit 1
}

export SEED_TEST_TARGET=macos-x86-64
bash "$ROOT/tests/run_tests_native.sh"
rc=$?
if [ "$rc" -eq 0 ]; then
  echo "macos-x86-64-corpus: ok (293-case shared corpus, 4 documented skips)"
fi
exit "$rc"
