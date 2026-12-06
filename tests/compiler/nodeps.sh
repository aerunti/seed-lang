#!/usr/bin/env bash
# N9 P6 — Milestone B gate: the required paths (build the compiler,
# recompile the corpus, test, negative controls, cold chain) run with no
# Python visible on PATH. The PATH sandbox links every standard binary
# except python*/pypy*, and a tripwire refuses to run if an interpreter is
# still reachable.
set -u
set -o pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
if ! SANDBOX="$(mktemp -d)"; then
  echo "nodeps: FAIL — cannot create the sandbox directory" >&2
  exit 1
fi
trap 'rm -rf "$SANDBOX"' EXIT
BIN="$SANDBOX/bin"
mkdir -p "$BIN"

for dir in /usr/local/bin /usr/bin /bin; do
  [ -d "$dir" ] || continue
  find "$dir" -maxdepth 1 ! -type d ! \( -name 'python*' -o -name 'pypy*' \
    -o -name '*.py' \) -exec ln -sf {} "$BIN/" \; 2>/dev/null
done

if env PATH="$BIN" bash -c 'command -v python python3 pypy pypy3' \
     >/dev/null 2>&1; then
  echo "nodeps: FAIL — a Python interpreter is reachable in the sandbox" >&2
  exit 1
fi
echo "nodeps: sandbox PATH has no Python interpreter"

rc=0
# r12 left the required paths with its own retirement (N9 P7 scope: only
# compile/deploy/bench flows stay gated); the sandboxed set is what the
# Makefile still defines.
env PATH="$BIN" SHELL="$BIN/bash" \
  make -C "$ROOT" compiler test-native control-native compiler-cold seedbuild || rc=1
if [ "$rc" -eq 0 ]; then
  echo "nodeps: ok — required paths (compiler, test-native, control-native, compiler-cold, seedbuild) built and tested with no Python installed-path"
else
  echo "nodeps: FAIL — a required path needed Python or broke in the sandbox" >&2
fi
exit "$rc"
