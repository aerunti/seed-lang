#!/usr/bin/env bash
# run_broad_macos.sh - the host-agnostic half of gates-broad, natively.
#
# gates-broad on Linux mixes two kinds of checks:
#
#   * behavior: compile a program and compare its output (intersections,
#     truncation, diagnostics, parked, surface coverage), and
#   * host tooling: inspect the x86-64 ELF (`readelf`, `objdump`, byte
#     patterns, `gdb`), exercise Linux syscalls directly, or self-host the
#     compiler and compare emitted bytes.
#
# The second kind is about the Linux target, not about the compiler, so it does
# not have a macOS-arm64 equivalent.  This driver runs the first kind against
# the arm64 Mach-O backend: each program is compiled by seed0 through the Seed
# compiler source for `macos-arm64`, signed ad hoc and run natively.
set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT" || exit 1

if [ "$(uname -s)" != "Darwin" ] || [ "$(uname -m)" != "arm64" ]; then
  echo "broad-macos: skipped (requires macOS arm64)"
  exit 0
fi
command -v codesign >/dev/null 2>&1 || { echo "broad-macos: codesign required" >&2; exit 1; }

if ! make -C bootstrap seed0 >/tmp/broad-macos-bootstrap.log 2>&1; then
  echo "broad-macos: FAIL - seed0 did not build" >&2
  sed 's/^/  /' /tmp/broad-macos-bootstrap.log >&2
  exit 1
fi

TMP=$(mktemp -d "${TMPDIR:-/tmp}/seed-broad-macos.XXXXXX") || exit 1
trap 'rm -rf "$TMP"' EXIT

# macOS has no timeout(1). The behavior gates call it with integer seconds, so
# a tiny POSIX shim keeps those gates available on this host.
mkdir -p "$TMP/bin"
cat > "$TMP/bin/timeout" <<'EOF'
#!/bin/sh
d=$1
shift
"$@" &
pid=$!
( sleep "$d"; kill -TERM "$pid" 2>/dev/null ) &
watch=$!
wait "$pid"
rc=$?
kill "$watch" 2>/dev/null
exit "$rc"
EOF
chmod +x "$TMP/bin/timeout"
export PATH="$TMP/bin:$PATH"

# The shim maps the `seedc SOURCE OUTPUT [TARGET]` CLI onto
#   seed0 compiler/seedc.sd -- SOURCE OUTPUT macos-arm64
# and signs the result, so the behavior gates reuse their ordinary calls.
export SEED_LANG_ROOT="$ROOT"
export SEED_MACOS_SEED0="$ROOT/bootstrap/seed0"
export SEEDC="$ROOT/tests/lib/macos_seedc.sh"
export SEED_TEST_TARGET=macos-arm64
export SEED_SURFACE_HOST=macos

pass=0
fail=0
failed=""

run() { # run NAME COMMAND...
  local name=$1
  shift
  local log="$TMP/$name.log"
  if "$@" >"$log" 2>&1; then
    echo "broad-macos: ok - $name ($(tail -1 "$log"))"
    pass=$((pass + 1))
  else
    echo "broad-macos: FAIL - $name"
    sed 's/^/  /' "$log" | tail -12
    fail=$((fail + 1))
    failed="$failed $name"
  fi
}

run truncation bash tests/truncation.sh
run intersections bash tests/intersections.sh
run http-adoption bash tests/http_adoption.sh
run diagnostics bash tests/diagnostics.sh
run parked bash tests/parked.sh
run surface-coverage sh tools/surface_coverage.sh

echo "broad-macos: pass=$pass fail=$fail"
if [ "$fail" -ne 0 ]; then
  echo "broad-macos: FAIL -$failed" >&2
  exit 1
fi
echo "broad-macos: ok (behavior gates run through the arm64 Mach-O backend)"
