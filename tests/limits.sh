#!/usr/bin/env bash
# Compiler limits: the nesting depth and chain length the compiler accepts.
#
# These were accidental before 2026-11-12: every call reserved a fixed 32 KiB
# frame, so the compiler (itself a Seed program) refused ~18 nested parentheses
# and ~200 terms in a chain with "seedc: stack overflow". The frame is now sized
# per function and the measured ceiling moved to ~2000, which is a property worth
# keeping: a refactor that goes back to a fixed frame reintroduces the old limit
# and *only a gate notices*.
#
# Pinned here, with the exact boundary measured on this host:
#   accepted: 1000 nested parentheses (prints 1), 4000 terms (prints 4000),
#             800 index chains (prints 801)
#   refused:  1200 nested parentheses and 5000 terms, exit 1, with the message
# The accepted values sit just below the measured boundary (1000 parentheses and
# 4000 terms compile; 1200 parentheses and 5000 terms do not), so a regression fails
# here before a user meets it.
#
# Re-measured 2026-11-19 (P4 S2b): armed scopes now release their two frame
# slots at close (slot_bump + per-scope restore), so function frames are sized
# by the concurrent slot high-water instead of the accumulated one — ck_expr
# went 1936 -> 1008 bytes and the chain ceiling moved one notch (4000 refused
# became accepted; 5000 is refused). The parentheses and index-chain boundaries
# did not move (900 accepted, 1000 refused, re-verified same day). The pin
# keeps its shape: accepted just below the measured boundary, refused just
# above it, refusal clean (message, exit 1, no binary).
# Re-measured 2026-11-21 after scope-scan analysis began distinguishing direct
# allocations from transitive calls: 1000 parentheses now compile and run;
# 1200 still fail closed with the stack-overflow diagnostic.
# The accepted side asserts the *output*, not just the exit status: a compiler
# that emits a wrong program and exits 0 must not look green.
set -u
set -o pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CC="${CC:-cc}"
CASE_TIMEOUT="${SEED_TEST_CASE_TIMEOUT:-120}"
if ! TMP="$(mktemp -d)"; then
  echo "limits: cannot create a temporary directory" >&2
  exit 1
fi
trap 'rm -rf "$TMP"' EXIT
. "$ROOT/tests/lib/prebuilt.sh"

run_one() { # run_one <compiler> <src> <want-output>
  rm -f "$TMP/p.elf"
  timeout "$CASE_TIMEOUT" "$1" "$2" "$TMP/p.elf" >/dev/null 2>&1 || return 1
  [ -f "$TMP/p.elf" ] || return 1
  chmod +x "$TMP/p.elf"
  local out
  out="$(cd "$TMP" && timeout 60 ./p.elf 2>/dev/null)" || return 1
  [ "$out" = "$3" ]
}

gen_parens() { awk -v n="$1" 'BEGIN { s = "fn main() { let x = "; for (i = 0; i < n; i++) s = s "("; s = s "1"; for (i = 0; i < n; i++) s = s ")"; print s "; print(x); }" }' > "$2"; }
gen_chain()  { awk -v n="$1" 'BEGIN { s = "fn main() { let x = "; for (i = 0; i < n; i++) { if (i) s = s " + "; s = s "1" } print s "; print(x); }" }' > "$2"; }
gen_index()  { awk -v n="$1" 'BEGIN { s = "fn main() { let l = [1]; let y = 1"; for (i = 0; i < n; i++) s = s " + l[0]"; print s "; print(y); }" }' > "$2"; }

gen_parens 800 "$TMP/p800.sd"
gen_chain 4000 "$TMP/c4000.sd"
gen_index 800 "$TMP/i800.sd"
gen_parens 1000 "$TMP/p1000.sd"
gen_parens 1200 "$TMP/p1200.sd"
gen_chain 5000 "$TMP/c5000.sd"

if prebuilt_seedc; then
  echo "limits: using prebuilt compiler"
else
  echo "limits: building the compiler from the cold chain"
  if ! "$CC" -std=c11 -O2 -I "$ROOT/bootstrap" "$ROOT"/bootstrap/*.c -o "$TMP/seed0" 2>"$TMP/s0.err"; then
    echo "limits: FAIL — stage-0 build failed" >&2
    sed 's/^/  /' "$TMP/s0.err" >&2
    exit 1
  fi
  if ! (cd "$ROOT" && timeout 600 "$TMP/seed0" compiler/seedc.sd -- compiler/seedc.sd "$TMP/seedc") 2>"$TMP/self.err"; then
    echo "limits: FAIL — seedc did not compile under seed0" >&2
    sed 's/^/  /' "$TMP/self.err" >&2
    exit 1
  fi
  chmod +x "$TMP/seedc"
fi

fail=0
# Control: the accepted side asserts the *output*. Run the same program with an
# expected value it does not print; the check must fail, so a harness that only
# looked at the exit status cannot look green.
if run_one "$TMP/seedc" "$TMP/p800.sd" "2"; then
  echo "limits: FAIL — control: the output assertion accepted a wrong value" >&2
  exit 1
fi
echo "limits: ok — control: a wrong output is detected"
if ! run_one "$TMP/seedc" "$TMP/p1000.sd" "1"; then
  echo "limits: FAIL — 1000 nested parentheses did not compile to a working program" >&2
  fail=1
fi
if ! run_one "$TMP/seedc" "$TMP/c4000.sd" "4000"; then
  echo "limits: FAIL — a 4000-term chain did not compile to a working program" >&2
  fail=1
fi
if ! run_one "$TMP/seedc" "$TMP/i800.sd" "801"; then
  echo "limits: FAIL — an 800-link index chain did not compile to a working program" >&2
  fail=1
fi
for bad in p1200 c5000; do
  rm -f "$TMP/p.elf"
  timeout "$CASE_TIMEOUT" "$TMP/seedc" "$TMP/$bad.sd" "$TMP/p.elf" >/dev/null 2>"$TMP/$bad.err"
  rc=$?
  if [ "$rc" -ne 1 ] || ! grep -q 'seedc: stack overflow' "$TMP/$bad.err"; then
    echo "limits: FAIL — $bad should be refused with the stack-overflow message (rc=$rc)" >&2
    sed 's/^/  /' "$TMP/$bad.err" | head -2 >&2
    fail=1
  fi
  if [ -f "$TMP/p.elf" ]; then
    echo "limits: FAIL — $bad left a binary behind" >&2
    fail=1
  fi
done

if [ "$fail" -ne 0 ]; then
  echo "limits: FAIL" >&2
  exit 1
fi
echo "limits: ok (1000 nested parentheses, 4000-term chain, 800 index links compile and run; 1200 parentheses and 5000 terms refused, no binary left)"
