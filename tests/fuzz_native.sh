#!/usr/bin/env bash
# N9 P7 (condition 3) — native twin of `make fuzz`. Deterministic
# robustness fuzz for the Seed compiler: random input must produce a clean
# refusal (exit 1, diagnostic on stderr) or acceptance, never a host crash
# (signal), never a timeout. Same contract as tests/test_fuzz_smoke.py,
# gated with no Python anywhere: the compiler comes from the cold chain
# (cc -> seed0 -> S1) and the corpus from awk's seeded PRNG (deterministic
# per toolchain, recorded below).
#   SEED_FUZZ_TOKENS=2000 SEED_FUZZ_BYTES=2000  corpus sizes
#   SEED_FUZZ_SEED_A=7 SEED_FUZZ_SEED_B=11      PRNG seeds
set -u
set -o pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CC="${CC:-cc}"
STAGE0_CFLAGS="${STAGE0_CFLAGS:--std=c11 -O2 -Wall -Wextra}"
SELF_TIMEOUT="${SEED_TEST_SELF_TIMEOUT:-600}"
CASE_TIMEOUT="${SEED_FUZZ_CASE_TIMEOUT:-10}"
NT="${SEED_FUZZ_TOKENS:-2000}"
NB="${SEED_FUZZ_BYTES:-2000}"
SEEDA="${SEED_FUZZ_SEED_A:-7}"
SEEDB="${SEED_FUZZ_SEED_B:-11}"

if ! TMP="$(mktemp -d)"; then
  echo "fuzz-native: failed to create temporary directory" >&2
  exit 1
fi
trap 'rm -rf "$TMP"' EXIT
SEEDC_SOURCE="$ROOT/compiler/seedc.sd"

if [ -n "${SEEDC:-}" ] && [ -x "${SEEDC}" ] && [ "${COLD_CHAIN_ONLY:-0}" != "1" ]; then
  cp "$SEEDC" "$TMP/S1"
  chmod +x "$TMP/S1"
  if [ -n "${SEED0:-}" ] && [ -x "${SEED0}" ]; then
    cp "$SEED0" "$TMP/seed0"
    chmod +x "$TMP/seed0"
  else
    if ! "$CC" $STAGE0_CFLAGS -I "$ROOT/bootstrap" "$ROOT"/bootstrap/*.c \
         -o "$TMP/seed0" 2>"$TMP/stage0.err"; then
      echo "fuzz-native: FAIL — stage-0 build failed:"
      sed 's/^/  /' "$TMP/stage0.err"
      exit 1
    fi
  fi
  echo "fuzz-native: using prebuilt compiler"
else
  if ! "$CC" $STAGE0_CFLAGS -I "$ROOT/bootstrap" "$ROOT"/bootstrap/*.c \
       -o "$TMP/seed0" 2>"$TMP/stage0.err"; then
    echo "fuzz-native: FAIL — stage-0 build failed:"
    sed 's/^/  /' "$TMP/stage0.err"
    exit 1
  fi
  if ! (cd "$ROOT" && timeout "$SELF_TIMEOUT" "$TMP/seed0" "$SEEDC_SOURCE" -- "$SEEDC_SOURCE" "$TMP/S1" \
        2>"$TMP/self.err"); then
    echo "fuzz-native: FAIL — seedc did not compile under seed0:"
    sed 's/^/  /' "$TMP/self.err"
    exit 1
  fi
  chmod +x "$TMP/S1"
  echo "fuzz-native: compiler from the cold chain (cc -> seed0 -> S1), no Python"
fi

# Phase A: token soup — random programs from the language vocabulary.
awk -v seed="$SEEDA" -v n="$NT" 'BEGIN {
  srand(seed)
  ntok = split("fn main ( ) { } let x = 1 ; if else while for in 0 .. 3 return struct P : int pub import \"a.sd\" unsafe ref + * [ ] , . true false && || == spawn parallel join rune", TOK, " ")
  for (c = 0; c < n; c++) {
    out = ""
    k = int(rand() * 25) + 1
    for (i = 0; i < k; i++) {
      if (i > 0) out = out " "
      out = out TOK[int(rand() * ntok) + 1]
    }
    print out
  }
}' > "$TMP/cases_a"

# Phase B: byte soup — random printable characters.
awk -v seed="$SEEDB" -v n="$NB" 'BEGIN {
  srand(seed)
  for (c = 0; c < n; c++) {
    out = ""
    k = int(rand() * 120) + 1
    for (i = 0; i < k; i++) {
      out = out sprintf("%c", 32 + int(rand() * 95))
    }
    print out
  }
}' > "$TMP/cases_b"
cat "$TMP/cases_a" "$TMP/cases_b" > "$TMP/cases"

refused=0; accepted=0; bad=0
while IFS= read -r line; do
  printf '%s\n' "$line" > "$TMP/c.sd"
  timeout "$CASE_TIMEOUT" "$TMP/S1" --check "$TMP/c.sd" \
    >/dev/null 2>"$TMP/c.err"
  rc=$?
  if [ "$rc" -eq 0 ]; then
    accepted=$((accepted + 1))
    # A case that parses and checks must also survive the emitter.
    rm -f "$TMP/c.elf"
    timeout "$CASE_TIMEOUT" "$TMP/S1" "$TMP/c.sd" "$TMP/c.elf" \
      >/dev/null 2>"$TMP/full.err"
    frc=$?
    if [ "$frc" -ne 0 ] && { [ "$frc" -eq 124 ] || [ "$frc" -gt 128 ] \
        || ! grep -q 'seedc:' "$TMP/full.err"; }; then
      bad=$((bad + 1))
      echo "fuzz-native: FAIL (emit rc=$frc) input: $line"
    fi
  elif [ "$rc" -eq 1 ] && grep -q 'seedc:' "$TMP/c.err"; then
    refused=$((refused + 1))
  else
    bad=$((bad + 1))
    echo "fuzz-native: FAIL (check rc=$rc) input: $line"
    sed 's/^/  /' "$TMP/c.err" | head -3
  fi
  rm -f "$TMP/c.elf"
done < "$TMP/cases"


total=$((NT + NB))
if [ "$bad" -ne 0 ]; then
  echo "fuzz-native: FAIL — $bad/$total hard crashes, timeouts or silent exits"
  exit 1
fi
echo "fuzz-native: ok ($total random inputs — $refused clean refusals, $accepted accepted and emitter-checked, no crash)"

# Second parser under test: seed0 itself (the bootstrap root). Same corpus,
# same contract — every input ends in acceptance or in a diagnostic exit 1,
# never in a signal or a timeout.
s0_bad=0; s0_refused=0; s0_accepted=0
while IFS= read -r line; do
  printf '%s\n' "$line" > "$TMP/c.sd"
  rm -f "$TMP/c0.elf"
  timeout "$CASE_TIMEOUT" "$TMP/seed0" "$TMP/c.sd" "$TMP/c0.elf" \
    >/dev/null 2>"$TMP/c0.err"
  rc=$?
  if [ "$rc" -eq 0 ]; then
    s0_accepted=$((s0_accepted + 1))
  elif [ "$rc" -eq 1 ] && [ -s "$TMP/c0.err" ]; then
    s0_refused=$((s0_refused + 1))
  else
    s0_bad=$((s0_bad + 1))
    echo "fuzz-native: FAIL (seed0 rc=$rc) input: $line"
    sed 's/^/  /' "$TMP/c0.err" | head -3
  fi
  rm -f "$TMP/c0.elf"
done < "$TMP/cases"

if [ "$s0_bad" -ne 0 ]; then
  echo "fuzz-native: FAIL — seed0: $s0_bad/$total hard crashes, timeouts or silent exits"
  exit 1
fi
echo "fuzz-native: ok seed0 ($total random inputs — $s0_refused clean refusals, $s0_accepted accepted, no crash)"
