#!/usr/bin/env bash
# Truncation robustness: a source file cut at any byte must be *refused with a
# message*, never crash the compiler. The parser reads a token stream from a
# buffer, so an input that ends mid-token, mid-string, mid-comment or mid-
# expression is the cheapest way to reach its end-of-input paths; those paths
# are not covered by the corpus, which only contains complete programs.
#
# Contract per case: exit 0 (the truncation happened to be a complete program)
# or exit 1 (a refusal with a message). Anything else — a signal, a timeout — is
# a failure. Output on stdout is not inspected: only the exit status class is.
set -u
set -o pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CC="${CC:-cc}"
if ! TMP="$(mktemp -d)"; then
  echo "truncation: cannot create a temporary directory" >&2
  exit 1
fi
trap 'rm -rf "$TMP"' EXIT
. "$ROOT/tests/lib/prebuilt.sh"

# check_one <compiler> <source>: 0 = refused or accepted, 1 = crashed/timed out
check_one() {
  timeout 20 "$1" "$2" "$TMP/t.elf" >/dev/null 2>&1
  local rc=$?
  if [ "$rc" -eq 0 ] || [ "$rc" -eq 1 ]; then
    return 0
  fi
  echo "truncation: FAIL — rc=$rc (signal or timeout) on $2" >&2
  return 1
}

# The control runs before the expensive build every time: a compiler that dies
# with a signal must be reported as a failure, so a harness that stopped
# classifying exit statuses cannot look green.
printf '#!/bin/sh\nkill -SEGV $$\n' > "$TMP/segv"
chmod +x "$TMP/segv"
head -c 40 "$ROOT/examples/31_enums.sd" > "$TMP/cut.sd"
if check_one "$TMP/segv" "$TMP/cut.sd" 2>/dev/null; then
  echo "truncation: FAIL — control: a compiler killed by a signal was accepted" >&2
  exit 1
fi
echo "truncation: ok — control: a dying compiler is detected"

if prebuilt_seedc; then
  echo "truncation: using prebuilt compiler"
else
  echo "truncation: building the compiler from the cold chain"
  if ! "$CC" -std=c11 -O2 -I "$ROOT/bootstrap" "$ROOT"/bootstrap/*.c \
       -o "$TMP/seed0" 2>"$TMP/stage0.err"; then
    echo "truncation: FAIL — stage-0 build failed" >&2
    sed 's/^/  /' "$TMP/stage0.err" >&2
    exit 1
  fi
  if ! (cd "$ROOT" && timeout 600 "$TMP/seed0" compiler/seedc.sd -- \
         compiler/seedc.sd "$TMP/seedc") 2>"$TMP/self.err"; then
    echo "truncation: FAIL — seedc did not compile under seed0" >&2
    sed 's/^/  /' "$TMP/self.err" >&2
    exit 1
  fi
  chmod +x "$TMP/seedc"
fi

fail=0
cases=0
for src in "$ROOT"/examples/*.sd; do
  # GNU stat first (the Linux gate), BSD/macOS stat second.
  n=$(stat -c%s "$src" 2>/dev/null || stat -f%z "$src")
  [ "$n" -gt 12 ] || continue
  # deterministic offsets: early (mid-header), the middle, and near the end
  for off in 1 3 7 12 $((n / 3)) $((n / 2)) $((n - 7)) $((n - 1)); do
    [ "$off" -ge 1 ] && [ "$off" -lt "$n" ] || continue
    head -c "$off" "$src" > "$TMP/cut.sd"
    cases=$((cases + 1))
    check_one "$TMP/seedc" "$TMP/cut.sd" || fail=1
  done
done

if [ "$fail" -ne 0 ]; then
  echo "truncation: FAIL" >&2
  exit 1
fi
echo "truncation: ok ($cases truncated sources, all refused or accepted, none crashed)"
