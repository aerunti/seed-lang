#!/usr/bin/env bash
# Mutation differential: two compilers, one mutated input, one answer.
#
# The corpus gate compares seedc-built-by-seed0 and the native seedc on programs
# that are *complete and valid*. This gate mutates those programs --
# a deleted line, a duplicated line, a truncated line, an extra statement -- and
# requires the two compilers to agree on every one:
#
#   both accept   -> the emitted ELF must be byte-identical
#   both refuse   -> each must say why with a `seedc:` diagnostic
#   disagree      -> FAIL (one accepts what the other refuses)
#   either crashes or times out -> FAIL
#
# The mutations are deterministic (derived from each file's size), so a failure
# is reproducible. Near-valid input is where the two implementations diverge if
# they diverge at all; the fuzz gate covers random soup, which rarely parses.
set -u
set -o pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CC="${CC:-cc}"
CASE_TIMEOUT="${SEED_TEST_CASE_TIMEOUT:-20}"
if ! TMP="$(mktemp -d)"; then
  echo "mutation: cannot create a temporary directory" >&2
  exit 1
fi
trap 'rm -rf "$TMP"' EXIT

if [ -n "${SEEDC:-}" ] && [ -x "$SEEDC" ] && [ -n "${SEEDC_SELF:-}" ] && [ -x "$SEEDC_SELF" ]; then
  cp "$SEEDC" "$TMP/native"
  cp "$SEEDC_SELF" "$TMP/stage0c"
  chmod +x "$TMP/native" "$TMP/stage0c"
  echo "mutation: using prebuilt compiler pair"
else
  echo "mutation: building both compilers (cc -> seed0 -> native seedc)"
  if ! "$CC" -std=c11 -O2 -I "$ROOT/bootstrap" "$ROOT"/bootstrap/*.c \
       -o "$TMP/seed0" 2>"$TMP/stage0.err"; then
    echo "mutation: FAIL — stage-0 build failed" >&2
    sed 's/^/  /' "$TMP/stage0.err" >&2
    exit 1
  fi
  # Two compilers, one source: seedc compiled by seed0 (the C bootstrap) and seedc
  # compiled natively by itself. seed0 is NOT a general Seed compiler -- it only
  # handles the bootstrap dialect seedc.sd is written in, so comparing seed0
  # against native *on examples* would compare two different languages.
  if ! (cd "$ROOT" && timeout 600 "$TMP/seed0" compiler/seedc.sd -- \
         compiler/seedc.sd "$TMP/native") 2>"$TMP/self.err"; then
    echo "mutation: FAIL — seedc did not compile under seed0" >&2
    sed 's/^/  /' "$TMP/self.err" >&2
    exit 1
  fi
  chmod +x "$TMP/native"
  if ! (cd "$ROOT" && timeout 600 "$TMP/native" compiler/seedc.sd \
         "$TMP/stage0c") 2>"$TMP/stage0c.err"; then
    echo "mutation: FAIL — the native seedc did not compile seedc.sd" >&2
    sed 's/^/  /' "$TMP/stage0c.err" >&2
    exit 1
  fi
  chmod +x "$TMP/stage0c"
fi
# Control hook: MUTATION_B replaces the native side with another compiler. The
# control run builds one from a patched tree and requires this gate to go red.
B="${MUTATION_B:-$TMP/native}"

fail=0
cases=0
agree_ok=0
agree_refuse=0

one() { # one <compiler> <src> <out.elf> <log>
  rm -f "$3"
  timeout "$CASE_TIMEOUT" "$1" "$2" "$3" >"$4.out" 2>"$4.err"
  return $?
}

for src in "$ROOT"/examples/*.sd; do
  n=$(stat -c%s "$src")
  lines=$(grep -c "" "$src")
  [ "$lines" -ge 4 ] || continue
  k=$(( (n % (lines - 1)) + 1 ))
  for kind in delline dupline truncate extra; do
    case $kind in
      delline)  awk -v k="$k" 'NR != k' "$src" > "$TMP/m.sd" ;;
      dupline)  awk -v k="$k" '{print} NR == k {print}' "$src" > "$TMP/m.sd" ;;
      truncate) awk -v k="$k" 'NR == k {sub(/.$/, "")} {print}' "$src" > "$TMP/m.sd" ;;
      extra)    awk -v k="$k" '{print} NR == k {print "let zz_mut = 1;"}' "$src" > "$TMP/m.sd" ;;
    esac
    cases=$((cases + 1))
    one "$TMP/stage0c" "$TMP/m.sd" "$TMP/a.elf" "$TMP/a"; ra=$?
    one "$B" "$TMP/m.sd" "$TMP/b.elf" "$TMP/b"; rb=$?

    if [ "$ra" -gt 1 ] || [ "$rb" -gt 1 ]; then
      echo "mutation: FAIL — crash on $kind $(basename "$src"): seed0-built=$ra native=$rb" >&2
      fail=1
      continue
    fi
    if [ "$ra" -ne "$rb" ]; then
      echo "mutation: FAIL — disagree on $kind $(basename "$src"): seed0-built=$ra native=$rb" >&2
      sed 's/^/  seed0-built: /' "$TMP/a.err" | head -2 >&2
      sed 's/^/  native: /' "$TMP/b.err" | head -2 >&2
      fail=1
      continue
    fi
    if [ "$ra" -eq 1 ]; then
      if ! grep -q 'seedc:' "$TMP/a.err" || ! grep -q 'seedc:' "$TMP/b.err"; then
        echo "mutation: FAIL — refusal without a diagnostic on $kind $(basename "$src")" >&2
        fail=1
        continue
      fi
      agree_refuse=$((agree_refuse + 1))
      continue
    fi
    if ! cmp -s "$TMP/a.elf" "$TMP/b.elf"; then
      echo "mutation: FAIL — both accept $kind $(basename "$src") but emit different ELFs" >&2
      fail=1
      continue
    fi
    agree_ok=$((agree_ok + 1))
  done
done

if [ "$fail" -ne 0 ]; then
  echo "mutation: FAIL" >&2
  exit 1
fi
echo "mutation: ok ($cases mutants: $agree_ok accepted with byte-identical ELFs, $agree_refuse refused by both with a diagnostic)"
