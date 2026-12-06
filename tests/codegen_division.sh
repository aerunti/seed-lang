#!/usr/bin/env bash
# codegen_division.sh — the §6.1 division table and the byte assertions,
# through the native compiler of this tree.
#
# Twin of tests/test_codegen_division.py's NativeCompilerDivision class, and
# of its DivisionSemantics class minus the legs that belonged to layers this
# repository is losing: the prototype backend and the interpreter oracle are
# retired with Python (docs/ROADMAP.md), so the third oracle —
# the document's rule, written out in bash int64 arithmetic — now checks the
# compiled binary directly. The rule is the thing under test, not the
# cleverness: the backend reduces constant power-of-two divisors to a bias
# and a shift, which is only legal while integer division truncates toward
# zero, `%` follows the sign of the dividend, and INT_MIN / -1 wraps instead
# of faulting.
#
# The byte assertions count emitted instructions: a reduction with no bytes
# evidence is a reduction that will silently disappear in a refactor, and the
# %251 case is the negative control — without it, a compiler that never
# optimises would pass the shift test by accident.
set -u
export LC_ALL=C

ROOT="$(cd "$(dirname "$0")/.." && pwd)"

TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT

status=0
fail() { echo "codegen_division FAIL: $1" >&2; status=1; }
ok() { echo "codegen_division ok: $1"; }

[ -x "$ROOT/bootstrap/seed0" ] || make -C "$ROOT/bootstrap" seed0 >/dev/null 2>&1
NC_ERR="$TMPD/native.err"
NC_PATH="$(SEED_ROOT="$ROOT" "${SEED0:-$ROOT/bootstrap/seed0}" \
  "$ROOT/tools/seed/native_compiler.sd" 2>"$NC_ERR")" || true
NC_NOTE="$(cat "$NC_ERR")"
if [ -z "$NC_PATH" ] || [ ! -x "$NC_PATH" ]; then
  echo "codegen_division FAIL: no native compiler to test (${NC_NOTE:-unknown})" >&2
  exit 1
fi
echo "codegen_division: compiler: ${NC_NOTE:-built}"

INT_MIN=$(( -(1 << 63) ))
INT_MAX=$(( (1 << 63) - 1 ))

# dividend divisor — powers of two (reduced), other constants, negatives, and
# both extremes of the range: the same table the python test carried.
PAIRS=("7 2" "-7 2" "9 8" "-9 8" "-8 4" "-3 2" "1 2" "-1 2"
       "12345678 1024" "-12345678 1024" "-999999999999 64"
       "$INT_MAX 2" "$INT_MIN 2" "$INT_MIN 8" "$INT_MIN 4096" "0 2"
       "7 1" "-7 1" "12345678 3" "12345678 251" "12345677 7"
       "-7 -2" "$INT_MIN -2" "$INT_MIN -1" "$INT_MAX -1" "-1 -1")

# The rule of docs/LANGUAGE.md §6.1: truncate toward zero, remainder keeps
# the dividend's sign, results wrap as int64. bash / and % already truncate
# toward zero and take the dividend's sign; only the INT_MIN / -1 pair needs
# the wrap spelled out, because $(( x / -1 )) faults where int64 must wrap.
expected_qr() { # <dividend> <divisor> -> "quotient remainder"
  local x="$1" d="$2" q r
  if [ "$d" = "-1" ]; then
    q=$(( 0 - x ))
  else
    q=$(( x / d ))
  fi
  r=$(( x - d * q ))
  printf '%s %s\n' "$q" "$r"
}

# source_div <file> <pairs...>: the table as one Seed program, as the python
# test generated it — let-bound dividends, so the divisor is the only constant
# the compiler sees.
source_div() {
  local out="$1"; shift
  local i=0 line
  {
    printf 'fn main() {\n'
    for line in "$@"; do
      local x="${line%% *}" d="${line##* }"
      printf '  let v%s = %s;\n' "$i" "$x"
      printf '  print(v%s / %s);\n' "$i" "$d"
      printf '  print(v%s %% %s);\n' "$i" "$d"
      i=$(( i + 1 ))
    done
    printf '}\n'
  } > "$out"
}

# compile_sd <program.sd> <binary>: seedc, then the execute bit it leaves off.
compile_sd() {
  if ! timeout 120 "$NC_PATH" "$1" "$2" >"$2.build.err" 2>&1; then
    fail "seedc did not compile $(basename "$1"): $(tail -1 "$2.build.err")"
    return 1
  fi
  chmod +x "$2"
}

# count_bytes <file> <hexpattern>: occurrences in the emitted bytes.
count_bytes() {
  od -An -tx1 -v "$1" | tr -d ' \n\t' | grep -o "$2" | wc -l | tr -d ' '
}

# ---------------------------------------------------------- the §6.1 table
source_div "$TMPD/div.sd" "${PAIRS[@]}"
if compile_sd "$TMPD/div.sd" "$TMPD/div"; then
  timeout 120 "$TMPD/div" >"$TMPD/div.out" 2>"$TMPD/div.err"
  divrc=$?
  if [ "$divrc" -ne 0 ]; then
    # INT_MIN / -1 reaching idiv faults with SIGFPE; a defined wrap exits 0.
    fail "the table binary died (exit $divrc): $(tail -1 "$TMPD/div.err")"
  else
    bad=0
    i=0
    for line in "${PAIRS[@]}"; do
      read -r want_q want_r <<<"$(expected_qr "${line%% *}" "${line##* }")"
      got_q=$(sed -n "$(( 2 * i + 1 ))p" "$TMPD/div.out")
      got_r=$(sed -n "$(( 2 * i + 2 ))p" "$TMPD/div.out")
      if [ "$got_q" != "$want_q" ] || [ "$got_r" != "$want_r" ]; then
        bad=$(( bad + 1 ))
        if [ "$bad" = 1 ]; then
          fail "table pair ($line): got [$got_q, $got_r], want [$want_q, $want_r]"
        fi
      fi
      i=$(( i + 1 ))
    done
    if [ "$bad" -eq 0 ]; then
      ok "the native compiler follows the rules of §6.1 on all $i pairs"
    else
      fail "$bad of $i table pairs disagreed with the documented rule"
    fi
    # The two pins that name themselves, as the python test did: a wrong
    # answer here must be reported as that answer, not only inside the table.
    pair_index() { # <pair> -> 0-based position in PAIRS
        local j=0 line
        for line in "${PAIRS[@]}"; do
            [ "$line" = "$1" ] && { echo "$j"; return 0; }
            j=$(( j + 1 ))
        done
        return 1
    }
    if idx=$(pair_index "-7 2"); then
        got=$(sed -n "$(( 2 * idx + 1 )),$(( 2 * idx + 2 ))p" "$TMPD/div.out" | tr '\n' ' ')
        [ "$got" = "-3 -1 " ] && ok "-7 / 2 truncates toward zero (-3, remainder -1)" \
          || fail "negative dividend truncated wrong: [$got]"
    else
        fail "the pair (-7, 2) is no longer in the table"
    fi
    if idx=$(pair_index "$INT_MIN -1"); then
        got=$(sed -n "$(( 2 * idx + 1 ))p" "$TMPD/div.out")
        [ "$got" = "$INT_MIN" ] && ok "INT_MIN / -1 wraps to INT_MIN instead of faulting" \
          || fail "INT_MIN / -1 answered $got, not INT_MIN"
    else
        fail "the pair (INT_MIN, -1) is no longer in the table"
    fi
  fi
fi

# ------------------------------------------------------- the emitted bytes
# power-of-two constants: no idiv through rbx anywhere, and the shift present
body="fn main() {
  let a = 12345678;
  let b = 0 - 12345678;"
for d in 2 4 8 1024; do
  body="$body
  print(a / $d);
  print(b % $d);"
done
body="$body
}"
printf '%s\n' "$body" > "$TMPD/pow2.sd"
if compile_sd "$TMPD/pow2.sd" "$TMPD/pow2"; then
  idiv=$(count_bytes "$TMPD/pow2" 48f7fb)
  sar=$(count_bytes "$TMPD/pow2" 48c1f8)
  [ "$idiv" = 0 ] && ok "no divide reaches the bytes for power-of-two constants (idiv=0)" \
    || fail "seedc still divides by a power-of-two constant (idiv=$idiv)"
  [ "$sar" -gt 0 ] && ok "the reduction is present in the emitted bytes (sar-imm=$sar)" \
    || fail "seedc emits no shift either, so the mirror is not being reached at all"
fi

# the negative control: 251 is not a power of two, and the general path must
# show it. Without this, the test above passes for a compiler that never
# divides at all.
printf 'fn main() {\n  let v0 = 12345678;\n  print(v0 / 251);\n  print(v0 %% 251);\n}\n' \
  > "$TMPD/div251.sd"
if compile_sd "$TMPD/div251.sd" "$TMPD/div251"; then
  idiv=$(count_bytes "$TMPD/div251" 48f7fb)
  [ "$idiv" -gt 0 ] && ok "a non-power-of-two constant still divides (idiv=$idiv)" \
    || fail "the %251 negative control found no divide: either the magic multiply landed (then update this expectation) or the counted pattern moved"
fi

exit "$status"
