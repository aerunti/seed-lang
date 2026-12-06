#!/usr/bin/env bash
# compiler — scalar seedc: compiles let/arithmetic/print/if/while/for/functions
# and structs with int fields (literal, field, copy by value).
# Gate: stdout equals the reviewed golden in tests/compiler/goldens/ on the
# corpus (N9 P6: goldens replace the interpreter as execution oracle),
# negatives without a binary, and a negative control that mutates the ELF payload.
#
# The corpus is compiled by the native seedc built from this tree through
# tools/seed/seedbuild.sd: its cache key binds source, stage-0 and C toolchain,
# and a cache miss compiles through the cold chain (cc -> seed0 -> S1), never
# through a Python interpreter of Seed. seedc.sd itself is checked by the
# Seed checker (--check), not by the Python checker. A fixed stage-0 sample
# must still emit byte-identical ELFs — that anchor keeps the cocoon (seed0
# running seedc.sd) honest against the native compiler. With
# COMPILER_FORCE_STAGE0=1 the whole corpus goes back through it.
set -u
set -o pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/timeout.sh"

# Linux emits ELF; macOS needs a Mach-O mode word and an ad-hoc signature
# before any emitted binary can run. The compiler itself is signed by
# seedbuild, but every corpus artifact needs the same treatment.
HOST_TARGET=""
BUILD_TARGET=""
LIR_CAPABLE=1
case "$(uname -s)/$(uname -m)" in
  Darwin/arm64)
    HOST_TARGET="macos-arm64"
    BUILD_TARGET="--target macos-arm64"
    LIR_CAPABLE=0
    ;;
  Darwin/x86_64)
    HOST_TARGET="macos-x86-64"
    BUILD_TARGET="--target macos-x86-64"
    LIR_CAPABLE=0
    ;;
esac
sign_bin() {
  if [ -z "$HOST_TARGET" ]; then return 0; fi
  if command -v codesign >/dev/null 2>&1; then
    codesign --force --sign - "$1" >/dev/null 2>&1 || return 1
  fi
}

CC="${CC:-cc}"
COMPILE_TIMEOUT="${SEED_TEST_COMPILE_TIMEOUT:-120}"
RUN_TIMEOUT="${SEED_TEST_RUN_TIMEOUT:-30}"
BUILD_TIMEOUT="${SEED_TEST_BUILD_TIMEOUT:-1800}"
if ! TMP="$(mktemp -d)"; then
  echo "compiler: failed to create temporary directory" >&2
  exit 1
fi
trap 'rm -rf "$TMP"' EXIT
status=0

SEEDC="$ROOT/compiler/seedc.sd"
NATIVE="$TMP/seedc_native"

# stage-0 cocoon (N9 P3): the anchor compiler. Prefer an existing seed0;
# otherwise build it from the tree with the system C compiler.
STAGE0="${SEED0:-$ROOT/bootstrap/seed0}"
if [ ! -x "$STAGE0" ]; then
  STAGE0="$TMP/seed0"
  if ! "$CC" -std=c11 -O2 -Wall -Wextra -I "$ROOT/bootstrap" \
       "$ROOT"/bootstrap/*.c -o "$STAGE0" 2>"$TMP/stage0.err"; then
    echo "compiler: FAIL — the stage-0 (seed0) build failed:"
    sed 's/^/  /' "$TMP/stage0.err"
    exit 1
  fi
fi

# Raw compiles keep the emitted image unsigned. `codesign` derives its
# identifier from the file name, so two byte-identical images signed under
# different names stop comparing equal; the byte-identity anchor must compare
# raw bytes, and only the copy that will run is signed.
compile_stage0_raw() {
  local src="$1" out="$2" err="$3"
  (cd "$ROOT" && timeout "$COMPILE_TIMEOUT" "$STAGE0" "$SEEDC" -- "$src" "$out" $HOST_TARGET 2>"$err")
}

compile_native_raw() {
  local src="$1" out="$2" err="$3"
  timeout "$COMPILE_TIMEOUT" "$NATIVE" "$src" "$out" $HOST_TARGET 2>"$err"
}

compile_stage0() {
  compile_stage0_raw "$@" || return 1
  sign_bin "$2"
}

compile_native() {
  compile_native_raw "$@" || return 1
  sign_bin "$2"
}

fail() {
  echo "FAIL $1"
  status=1
}

# User-call count for the inlining contracts. emit_scan_call (P4 S2b) emits a
# fixed five-record signature — two ACC saves, two frame-slot arg loads, the
# stub call — and armed-block exits plus inlined expansions' return paths now
# carry scan records, so counting raw `call` lines would confound the
# inliner's site-replacement delta with arena-scan chains (2026-11-19).
count_user_calls() {
  awk '
    function reset() { p = 0; a = 0; b = 0 }
    /^call / { c = c + 1 }
    $0 == "push acc" { if (p < 2) p = p + 1; else reset(); next }
    p == 2 && a == 0 && $0 ~ /^ld arg0, \[fp \+ -[0-9]+\]$/ { a = 1; next }
    p == 2 && a == 1 && b == 0 && $0 ~ /^ld arg1, \[fp \+ -[0-9]+\]$/ { b = 1; next }
    b == 1 && /^call @L[0-9]+$/ { s = s + 1; reset(); next }
    { reset() }
    END { print c - s + 0 }
  ' "$1"
}

if [ "${COMPILER_FORCE_STAGE0:-0}" = "1" ]; then
  compile() { compile_stage0 "$@"; }
  echo "compiler: compiling the whole corpus with seedc under seed0 (COMPILER_FORCE_STAGE0=1)"
  if ! (cd "$ROOT" && timeout "$COMPILE_TIMEOUT" "$STAGE0" "$SEEDC" -- --check "$SEEDC" \
        >/dev/null 2>"$TMP/selfcheck.err"); then
    fail "seedc self-check under stage-0"; cat "$TMP/selfcheck.err"
  fi
else
  if ! (cd "$ROOT" && timeout "$BUILD_TIMEOUT" "$STAGE0" tools/seed/seedbuild.sd -- build \
        "$SEEDC" --out "$NATIVE" $BUILD_TARGET); then
    echo "compiler: FAIL — the native seedc could not be built from this tree" >&2
    exit 1
  fi
  chmod +x "$NATIVE"
  compile() { compile_native "$@"; }
  if ! timeout "$COMPILE_TIMEOUT" "$NATIVE" --check "$SEEDC" 2>"$TMP/selfcheck.err"; then
    fail "seedc self-check (Seed checker)"; cat "$TMP/selfcheck.err"
  fi
fi

CORPUS="${COMPILER_CORPUS:-hello arith control recursion struct structfields globals globallist globalcont global_container_args byteswrite readfile escapes logica lacos bits paramcont paramstruct retstruct appendbytes buf buf_big bytesview bytes_value_copy buf_over list list_over list_big liststr liststruct liststruct_over str map conv refparam refnested refextra call_order_extra map_extra_arg container_value_args pushcall mapbig map256 manylocal shortcircuit bytes_slice bytes_slice_min listparam_lit rune rune8 f64 f64print mapcopy map400 mapref mapsix mapdobre call_list_element_ok bool_values bool_string token_compare bool_struct ref_struct_fields ref_struct_assign ref_struct_extra bool_conditions global_string_reassign global_string_ref global_int_ref return_local_struct return_local_struct_list return_local_two_lists struct_nested_calls f64_store bytes_arg_computed}"
read -r -a corpus_names <<< "$CORPUS"
for name in "${corpus_names[@]}"; do
  src="$ROOT/tests/compiler/$name.sd"
  golden="$ROOT/tests/compiler/goldens/$name.out"
  bin="$TMP/$name.elf"
  if ! compile "$src" "$bin" "$TMP/$name.err"; then
    fail "$name: compile"; cat "$TMP/$name.err"; continue
  fi
  chmod +x "$bin"
  if [ ! -f "$golden" ]; then
    fail "$name: golden missing"
    continue
  fi
  (cd "$TMP" && timeout "$RUN_TIMEOUT" "$bin") >"$TMP/$name.got" 2>"$TMP/$name.bin.err"
  got_exit=$?
  if [ "$got_exit" -eq 124 ]; then
    fail "$name: execution exceeded timeout"
    continue
  fi
  if [ "$got_exit" -ne 0 ]; then
    fail "$name: positive case failed (binary=$got_exit)"
    sed 's/^/  /' "$TMP/$name.bin.err"
    continue
  fi
  if ! diff -u "$golden" "$TMP/$name.got"; then
    fail "$name: divergent stdout (vs golden)"
  fi
done

# Negatives: diagnostic and no binary on disk. Read the list with a portable
# loop: macOS ships bash 3.2, which has no mapfile/readarray.
if [ ! -s "$ROOT/tests/compiler/negative_cases.txt" ]; then
  echo "compiler: FAIL empty negative corpus" >&2
  exit 1
fi
negative_cases=()
while IFS= read -r line; do
  [ -n "$line" ] && negative_cases+=("$line")
done < "$ROOT/tests/compiler/negative_cases.txt"
for name in "${negative_cases[@]}"; do
  rm -f "$TMP/$name.elf"
  if compile "$ROOT/tests/compiler/$name.sd" "$TMP/$name.elf" \
      "$TMP/$name.err"; then
    fail "$name.sd compiled"
  fi
  [ -e "$TMP/$name.elf" ] && fail "$name.sd produced a binary"
  grep -q "seedc:" "$TMP/$name.err" || fail "$name.sd without diagnostic"
done

# Stage-0 anchor (N9 P3): seedc running under seed0 must produce the same
# bytes as the native compiler on a fixed sample and still refuse the first
# negative. Skipped when COMPILER_CORPUS restricts the corpus (the gate control):
# the sample ELFs were never produced by the restricted loop.
if [ "${COMPILER_FORCE_STAGE0:-0}" != "1" ] && [ -z "${COMPILER_CORPUS:-}" ]; then
  read -r -a sample_names <<< "${COMPILER_STAGE0_SAMPLE:-hello arith control recursion struct map buf_big liststr str conv}"
  for name in "${sample_names[@]}"; do
    if ! compile_stage0_raw "$ROOT/tests/compiler/$name.sd" "$TMP/s0-$name.elf" \
        "$TMP/s0-$name.err"; then
      fail "$name: stage-0 anchor compile"; cat "$TMP/s0-$name.err"; continue
    fi
    if ! compile_native_raw "$ROOT/tests/compiler/$name.sd" "$TMP/raw-$name.elf" \
        "$TMP/raw-$name.err"; then
      fail "$name: native anchor compile"; cat "$TMP/raw-$name.err"; continue
    fi
    cmp -s "$TMP/s0-$name.elf" "$TMP/raw-$name.elf" \
      || fail "$name: stage-0 anchor image != native image"
  done
  first_negative="${negative_cases[0]}"
  rm -f "$TMP/anchor-neg.elf"
  if compile_stage0 "$ROOT/tests/compiler/$first_negative.sd" "$TMP/anchor-neg.elf" \
      "$TMP/anchor-neg.err"; then
    fail "stage-0 anchor: $first_negative.sd compiled"
  fi
  [ -e "$TMP/anchor-neg.elf" ] && fail "stage-0 anchor: $first_negative.sd produced a binary"
  echo "compiler: stage-0 anchor — ${#sample_names[@]} byte-identical compiles + $first_negative refused"
fi

# Fixed capacity: appending past the fixed container limit exits 1 with a message,
# and does not corrupt memory.
for name in list_index list_pop_empty liststr_index str_slice map_over map_missing conv_bad; do
  if ! compile "$ROOT/tests/compiler/$name.sd" "$TMP/$name.elf" "$TMP/$name.err"; then
    fail "$name: compile"; cat "$TMP/$name.err"; continue
  fi
  chmod +x "$TMP/$name.elf"
  timeout "$RUN_TIMEOUT" "$TMP/$name.elf" >/dev/null 2>"$TMP/$name.run.err"
  code=$?
  [ "$code" -ne 1 ] && fail "$name: exit $code, expected 1"
  grep -q "seedc:" "$TMP/$name.run.err" || fail "$name: no message"
done

# write_file with byte slicing: the content must come out the same as the buffer
if compile "$ROOT/tests/compiler/write_slice.sd" "$TMP/ws.elf" "$TMP/ws.err"; then
  chmod +x "$TMP/ws.elf"
  rm -f "$TMP/seedcore_s1.bin" "$TMP/seedcore_s2.bin"
  (cd "$TMP" && timeout "$RUN_TIMEOUT" ./ws.elf) >/dev/null 2>&1 || fail "write_slice: execution failed or exceeded timeout"
  for f in s1 s2; do
    got="$(od -An -tu1 "$TMP/seedcore_$f.bin" 2>/dev/null | tr -s ' ' | sed 's/^ //;s/ $//')"
    [ "$got" = "65 66 67 68" ] || fail "write_slice: $f = '$got'"
  done
else
  fail "write_slice: compile"; cat "$TMP/ws.err"
fi

# manyfn: 200 chained functions. The interpreter (Python) overflows the recursion
# stack, so the expectation is fixed: fa199() must return 199.
if compile "$ROOT/tests/compiler/manyfn.sd" "$TMP/mf.elf" "$TMP/mf.err"; then
  chmod +x "$TMP/mf.elf"
  got="$(timeout "$RUN_TIMEOUT" "$TMP/mf.elf" 2>/dev/null | tr -d '\n')" || fail "manyfn: execution failed or exceeded timeout"
  [ "$got" = "199" ] || fail "manyfn: output '$got', expected 199"
else
  fail "manyfn: compile"; cat "$TMP/mf.err"
fi

# large read_file: reads seedc.sd itself (167 KB) and checks the size
if compile "$ROOT/tests/compiler/readbig.sd" "$TMP/rb.elf" "$TMP/rb.err"; then
  chmod +x "$TMP/rb.elf"
  want="$(wc -c < "$SEEDC" | tr -d ' ')"
  got="$(timeout "$RUN_TIMEOUT" "$TMP/rb.elf" "$SEEDC" 2>/dev/null | tr -d ' ')" || fail "large read_file: execution failed or exceeded timeout"
  [ "$got" = "$want" ] || fail "large read_file: '$got' != '$want'"
else
  fail "large read_file: compile"; cat "$TMP/rb.err"
fi

# Dynamic source buffer (decision 2026-11-10, retires the 512 KiB cap): reads
# past the old limit must work — 524289 is the first byte past the retired
# cap and 1.1 MB proves sizing is really per-file. The perturbation control
# for this property is the old fixed-buffer stub: with it, both cases fail.
if [ -x "$TMP/rb.elf" ]; then
  caps_ok=1
  for size in 524289 1120000; do
    head -c "$size" /dev/zero > "$TMP/cap-$size.dat"
    got="$(timeout "$RUN_TIMEOUT" "$TMP/rb.elf" "$TMP/cap-$size.dat" 2>/dev/null | tr -d ' ')" \
      || { caps_ok=0; fail "dynamic read $size: execution failed"; }
    [ "$got" = "$size" ] || { caps_ok=0; fail "dynamic read $size: '$got' != '$size'"; }
  done
  # and a source file past the retired cap compiles and runs
  awk 'BEGIN{for (i = 0; i < 30000; i++) print "// padding for the retired cap " i; print "fn main() {"; print "  print(42);"; print "}"}' > "$TMP/cap_src.sd"
  if compile "$TMP/cap_src.sd" "$TMP/capsrc.elf" "$TMP/capsrc.err"; then
    chmod +x "$TMP/capsrc.elf"
    got="$(timeout "$RUN_TIMEOUT" "$TMP/capsrc.elf" 2>/dev/null | tr -d '\n')" || { caps_ok=0; fail "cap source: execution failed"; }
    [ "$got" = "42" ] || { caps_ok=0; fail "cap source: output '$got', expected 42"; }
  else
    caps_ok=0; fail "cap source: compile"; cat "$TMP/capsrc.err"
  fi
  [ "$caps_ok" = 1 ] && echo "compiler: dynamic source buffer — 524289/1.1 MB reads + >512 KiB source ok"
fi

# args(): the binary receives an argument and must read it back
if compile "$ROOT/tests/compiler/args.sd" "$TMP/ar.elf" "$TMP/ar.err"; then
  chmod +x "$TMP/ar.elf"
  printf 'abc' > "$TMP/arg.txt"
  got="$(cd "$TMP" && timeout "$RUN_TIMEOUT" ./ar.elf "$TMP/arg.txt" 2>/dev/null | tr '\n' ' ')" || fail "args: execution failed or exceeded timeout"
  [ "$got" = "args 1 3 97 " ] || fail "args: output '$got'"
else
  fail "args: compile"; cat "$TMP/ar.err"
fi

# bytes: write_file must produce exactly the expected bytes
if compile "$ROOT/tests/compiler/byteswrite.sd" "$TMP/bw.elf" "$TMP/bw.err"; then
  chmod +x "$TMP/bw.elf"
  rm -f "$TMP/seedcore_wf.bin"
  if (cd "$TMP" && timeout "$RUN_TIMEOUT" ./bw.elf > /dev/null 2>&1); then
    got="$(od -An -tu1 "$TMP/seedcore_wf.bin" 2>/dev/null | tr -s ' ' | sed 's/^ //;s/ $//')"
    [ "$got" = "65 66 67 10" ] || fail "byteswrite: file '$got'"
  else
    fail "byteswrite: execution failed"
  fi
else
  fail "byteswrite: compile"; cat "$TMP/bw.err"
fi

# Negative control: mutating the payload changes the output; the comparison must fail.
if [ -s "$TMP/hello.elf" ]; then
  cp "$TMP/hello.elf" "$TMP/mutant.elf"
  payload_off="$(grep -abo 'hello, world' "$TMP/mutant.elf" | head -n1 | cut -d: -f1)"
  if [ -z "$payload_off" ]; then
    fail "control: payload missing in ELF"
  elif ! printf 'H' | dd of="$TMP/mutant.elf" bs=1 seek="$payload_off" count=1 \
           conv=notrunc status=none; then
    fail "control: could not mutate the ELF"
  else
    chmod +x "$TMP/mutant.elf"
    sign_bin "$TMP/mutant.elf" || fail "control: codesign failed"
    timeout "$RUN_TIMEOUT" "$TMP/mutant.elf" >"$TMP/mutant.out" 2>/dev/null || fail "negative control: mutant did not run"
    if diff -q "$ROOT/tests/compiler/goldens/hello.out" "$TMP/mutant.out" >/dev/null 2>&1; then
      fail "negative control: mutant passed the comparison"
    fi
  fi
fi

# N10 L2 — cross-layer LIR parity: the native dump of the three spike
# constructs (indexed load with bounds check, string literal print, struct
# copy) must equal the recorded oracle dump byte-for-byte. Skipped when
# COMPILER_CORPUS restricts the corpus (the gate control), as for the stage-0
# anchor. The mutation control proves the comparison can fail.
if [ "$LIR_CAPABLE" = 1 ] && [ -z "${COMPILER_CORPUS:-}" ]; then
  lir_src="$ROOT/tests/compiler/lir3.sd"
  lir_gold="$ROOT/tests/compiler/goldens/lir3.oracle.dump"
  if [ "${COMPILER_FORCE_STAGE0:-0}" = "1" ]; then
    (cd "$ROOT" && timeout "$COMPILE_TIMEOUT" "$STAGE0" "$SEEDC" \
        -- "$lir_src" "$TMP/lir3.elf" lir $HOST_TARGET) >"$TMP/lir3.dump" 2>"$TMP/lir3.err"
  else
    timeout "$COMPILE_TIMEOUT" "$NATIVE" "$lir_src" "$TMP/lir3.elf" lir $HOST_TARGET \
        >"$TMP/lir3.dump" 2>"$TMP/lir3.err"
  fi
  if [ $? -ne 0 ]; then
    fail "lir: dump compilation failed"; cat "$TMP/lir3.err"
  elif ! diff -u "$lir_gold" "$TMP/lir3.dump"; then
    fail "lir: native LIR dump != oracle golden"
  else
    sign_bin "$TMP/lir3.elf" || fail "lir: codesign failed"
    chmod +x "$TMP/lir3.elf"
    (cd "$TMP" && timeout "$RUN_TIMEOUT" "$TMP/lir3.elf") >"$TMP/lir3.got" 2>/dev/null
    diff -q "$ROOT/tests/compiler/goldens/lir3.out" "$TMP/lir3.got" >/dev/null \
      || fail "lir: fixture output divergent (vs golden)"
    sed -e 's/16 : P/24 : P/' -e 's/arith mul/arith add/' -e 's/pow2 div/pow2 mod/' -e 's/mov div, acc/mov acc, div/' -e 's/ld acc, [acc + 0]/st [acc + 0], acc/' -e 's/jne @L/jz @L/' -e 's/movi acc : /movi idx : /' -e 's/^call @L/callz @L/' -e 's/^push acc/push dx/' -e 's/^lea /leax /' -e 's/^frame /framez /' -e 's/ld dx, [div + 8]/ld acc, [div + 8]/' "$TMP/lir3.dump" > "$TMP/lir3.mut"
    if diff -q "$lir_gold" "$TMP/lir3.mut" >/dev/null; then
      fail "lir mutation control: perturbed dump still matched"
    fi
    echo "compiler: LIR parity — native dump == oracle golden ($(wc -l < "$lir_gold") lines) + mutation control"
  fi
fi

# The LIR dump and the dump-shaped pass contracts below belong to the x86-64
# walker; the macOS sibling writer emits Mach-O without an LIR dump. The
# corpus, the negatives and the stage-0 anchor above still run there.
if [ "$LIR_CAPABLE" = 0 ]; then
  echo "compiler: LIR parity and opt contract skipped on $HOST_TARGET (x86-64 walker only)"
fi

# Pillar B (docs/DEVELOPMENT.md): the opt-in pass contract. Both modes
# are exercised on every compiler run; the fold must fire (ELF differs) and must
# not change the program (stdout equal), and defined runtime failures must
# stay runtime in both modes.
if [ "$LIR_CAPABLE" = 1 ] && [ "$status" -eq 0 ]; then
  opt_src="$ROOT/tests/compiler/optf.sd"
  opt_gold="$ROOT/tests/compiler/goldens/optf.out"
  timeout "$COMPILE_TIMEOUT" "$NATIVE" "$opt_src" "$TMP/opt0.elf" $HOST_TARGET || status=$?
  timeout "$COMPILE_TIMEOUT" "$NATIVE" "$opt_src" "$TMP/opt1.elf" opt $HOST_TARGET || status=$?
  for b in "$TMP/opt0.elf" "$TMP/opt1.elf"; do sign_bin "$b" || fail "opt: codesign failed"; done
  chmod +x "$TMP/opt0.elf" "$TMP/opt1.elf"
  (cd "$TMP" && timeout "$RUN_TIMEOUT" "$TMP/opt0.elf") > "$TMP/opt0.out" 2>/dev/null     || fail "opt: baseline fixture run failed"
  (cd "$TMP" && timeout "$RUN_TIMEOUT" "$TMP/opt1.elf") > "$TMP/opt1.out" 2>/dev/null     || fail "opt: folded fixture run failed"
  diff -q "$opt_gold" "$TMP/opt0.out" >/dev/null || fail "opt: baseline divergent (vs golden)"
  diff -q "$opt_gold" "$TMP/opt1.out" >/dev/null || fail "opt: folded output divergent (vs golden)"
  cmp -s "$TMP/opt0.elf" "$TMP/opt1.elf" && fail "opt: fold pass is dead (both modes emitted identical bytes)"
  # The arithi pass must show up as records in the opt LIR dump and must be
  # absent from the default dump (a route that never fires is a dead pass).
  timeout "$COMPILE_TIMEOUT" "$NATIVE" "$opt_src" "$TMP/opt2.elf" opt lir $HOST_TARGET > "$TMP/opt2.dump" 2>/dev/null || status=$?
  timeout "$COMPILE_TIMEOUT" "$NATIVE" "$opt_src" "$TMP/opt3.elf" lir $HOST_TARGET > "$TMP/opt3.dump" 2>/dev/null || status=$?
  # Since 2026-11-16 the immediate form is how a literal operand is encoded in
  # BOTH modes (DEVELOPMENT O4/D-D, first half): the control inverts, because the
  # regression to catch is now "default mode lost the immediate form", and
  # tests/codegen_branch.sh asserts it at the byte level for the default path.
  grep -q "^arithi " "$TMP/opt2.dump" || fail "opt: arithi produced no LIR records (dead pass)"
  grep -q "^arithi " "$TMP/opt3.dump" || fail "default: the immediate form is gone from the default path"
  # Pass 4 (arg-mov): the last register argument skips its push/pop
  # round-trip. Dump-shaped control on a fixture with exactly one
  # two-argument user call: the direct mov arg1, acc record must appear in
  # the opt dump and cannot appear in the default dump; both runs print 7.
  am_src="$ROOT/tests/compiler/argmov.sd"
  timeout "$COMPILE_TIMEOUT" "$NATIVE" "$am_src" "$TMP/am1.elf" opt lir $HOST_TARGET > "$TMP/am1.dump" 2>/dev/null || status=$?
  timeout "$COMPILE_TIMEOUT" "$NATIVE" "$am_src" "$TMP/am0.elf" lir $HOST_TARGET > "$TMP/am0.dump" 2>/dev/null || status=$?
  # Same restatement: the last argument no longer round-trips through the stack in
  # either mode, so the default dump must carry the record as well.
  grep -q "^mov arg1, acc$" "$TMP/am1.dump" || fail "opt: arg-mov produced no LIR records (dead pass)"
  grep -q "^mov arg1, acc$" "$TMP/am0.dump" || fail "default: the last argument still round-trips through the stack"
  for b in "$TMP/am0.elf" "$TMP/am1.elf"; do sign_bin "$b" || fail "opt: codesign failed"; done
  chmod +x "$TMP/am0.elf" "$TMP/am1.elf"
  (cd "$TMP" && timeout "$RUN_TIMEOUT" "$TMP/am0.elf") > "$TMP/am0.out" 2>/dev/null || fail "opt: arg-mov baseline run failed"
  (cd "$TMP" && timeout "$RUN_TIMEOUT" "$TMP/am1.elf") > "$TMP/am1.out" 2>/dev/null || fail "opt: arg-mov run failed"
  echo 7 | diff -q - "$TMP/am0.out" >/dev/null || fail "opt: arg-mov baseline divergent"
  diff -q "$TMP/am0.out" "$TMP/am1.out" >/dev/null || fail "opt: arg-mov output divergent (vs baseline)"
  timeout "$COMPILE_TIMEOUT" "$NATIVE" "$ROOT/tests/compiler/optz.sd" "$TMP/optz1.elf" opt $HOST_TARGET || status=$?
  sign_bin "$TMP/optz1.elf" || fail "opt: codesign failed"
  chmod +x "$TMP/optz1.elf"
  (cd "$TMP" && timeout "$RUN_TIMEOUT" "$TMP/optz1.elf") >/dev/null 2>&1
  rc_z=$?
  [ "$rc_z" -ne 0 ] || fail "opt: literal division by zero must stay a runtime failure"
  # Frame pass contract: the frame is sized to the function in BOTH modes
  # (2026-11-12). Depth-1000 recursion with eight live locals needs >30 MiB at the
  # old fixed 32 KiB frame and died in the default mode; both modes must print 7
  # now. The negative half moved to frame_deep.sd: 200000 calls with two locals is
  # ~16 MiB against the 7 MiB guard, so the guard must still fire -- a small frame
  # raises the ceiling, it does not remove it.
  timeout "$COMPILE_TIMEOUT" "$NATIVE" "$ROOT/tests/compiler/frame.sd" "$TMP/fr0.elf" $HOST_TARGET || status=$?
  timeout "$COMPILE_TIMEOUT" "$NATIVE" "$ROOT/tests/compiler/frame.sd" "$TMP/fr1.elf" opt $HOST_TARGET || status=$?
  for b in "$TMP/fr0.elf" "$TMP/fr1.elf"; do sign_bin "$b" || fail "frame: codesign failed"; done
  chmod +x "$TMP/fr0.elf" "$TMP/fr1.elf"
  (cd "$TMP" && timeout "$RUN_TIMEOUT" "$TMP/fr0.elf") >"$TMP/fr0.out" 2>/dev/null
  rc_fr0=$?
  [ "$rc_fr0" -eq 0 ] || fail "frame: default-mode run failed (rc=$rc_fr0); the frame pass is not live without opt"
  echo 7 | diff -q - "$TMP/fr0.out" >/dev/null || fail "frame: default-mode output divergent"
  (cd "$TMP" && timeout "$RUN_TIMEOUT" "$TMP/fr1.elf") >"$TMP/fr1.out" 2>/dev/null
  rc_fr1=$?
  [ "$rc_fr1" -eq 0 ] || fail "frame: shrunk-frame run failed (rc=$rc_fr1)"
  echo 7 | diff -q - "$TMP/fr1.out" >/dev/null || fail "frame: shrunk-frame output divergent"
  timeout "$COMPILE_TIMEOUT" "$NATIVE" "$ROOT/tests/compiler/frame_deep.sd" "$TMP/fr2.elf" $HOST_TARGET || status=$?
  sign_bin "$TMP/fr2.elf" || fail "frame: codesign failed"
  chmod +x "$TMP/fr2.elf"
  (cd "$TMP" && timeout "$RUN_TIMEOUT" "$TMP/fr2.elf") >"$TMP/fr2.out" 2>"$TMP/fr2.err"
  rc_fr2=$?
  [ "$rc_fr2" -eq 1 ] || fail "frame: 200000-deep run should die with exit 1 (rc=$rc_fr2)"
  grep -q 'seedc: stack overflow' "$TMP/fr2.err" || fail "frame: 200000-deep run lost the stack-overflow message"
  # Pass 5 (inlining): a plain int user call appearing as a let initializer is
  # replaced by the callee body in an isolated frame, one expansion per callee
  # name (the budget). Countable control on a fixture with two such sites: the
  # opt dump must carry exactly one call record fewer than the default dump -
  # the first site folds, the second is priced out and stays a call - the
  # bytes must differ (a pass emitting the same bytes is dead) and the printed
  # value must not move.
  in_src="$ROOT/tests/compiler/inlin.sd"
  in_gold="$ROOT/tests/compiler/goldens/inlin.out"
  timeout "$COMPILE_TIMEOUT" "$NATIVE" "$in_src" "$TMP/in0.elf" lir $HOST_TARGET > "$TMP/in0.dump" 2>/dev/null || status=$?
  timeout "$COMPILE_TIMEOUT" "$NATIVE" "$in_src" "$TMP/in1.elf" opt lir $HOST_TARGET > "$TMP/in1.dump" 2>/dev/null || status=$?
  for b in "$TMP/in0.elf" "$TMP/in1.elf"; do sign_bin "$b" || fail "opt: codesign failed"; done
  chmod +x "$TMP/in0.elf" "$TMP/in1.elf"
  (cd "$TMP" && timeout "$RUN_TIMEOUT" "$TMP/in0.elf") > "$TMP/in0.out" 2>/dev/null || fail "opt: inlining baseline run failed"
  (cd "$TMP" && timeout "$RUN_TIMEOUT" "$TMP/in1.elf") > "$TMP/in1.out" 2>/dev/null || fail "opt: inlining run failed"
  diff -q "$in_gold" "$TMP/in0.out" >/dev/null || fail "opt: inlining baseline divergent (vs golden)"
  diff -q "$in_gold" "$TMP/in1.out" >/dev/null || fail "opt: inlining output divergent (vs golden)"
  cmp -s "$TMP/in0.elf" "$TMP/in1.elf" && fail "opt: inlining pass is dead (both modes emitted identical bytes)"
  in_c0=$(count_user_calls "$TMP/in0.dump")
  in_c1=$(count_user_calls "$TMP/in1.dump")
  [ "$in_c1" -eq $((in_c0 - 1)) ] \
    || fail "opt: inlining replaced not-exactly-one call (default=$in_c0 opt=$in_c1)"
  # Scope isolation is guarded by the golden itself: the fixture names a
  # caller local exactly as a callee local does and feeds it to the second
  # call. A reviewed negative control (expansion emitted into the caller's
  # scope map instead of the isolated one) prints 41 where the pass prints
  # 37, so the two golden comparisons above are what catch the leak - a dump
  # text check cannot, because slot accesses carry roles, not source names.
  # The positions a let-initializer hook could never reach: the pass decides
  # at the single point where any call is emitted, so an operand of a binop,
  # an if condition, an argument of another call and a while condition are
  # sites too. inlex.sd calls one helper per position, and the budget of one
  # expansion per name then prices exactly four of them.
  ix_src="$ROOT/tests/compiler/inlex.sd"
  ix_gold="$ROOT/tests/compiler/goldens/inlex.out"
  timeout "$COMPILE_TIMEOUT" "$NATIVE" "$ix_src" "$TMP/ix0.elf" lir $HOST_TARGET > "$TMP/ix0.dump" 2>/dev/null || status=$?
  timeout "$COMPILE_TIMEOUT" "$NATIVE" "$ix_src" "$TMP/ix1.elf" opt lir $HOST_TARGET > "$TMP/ix1.dump" 2>/dev/null || status=$?
  for b in "$TMP/ix0.elf" "$TMP/ix1.elf"; do sign_bin "$b" || fail "opt: codesign failed"; done
  chmod +x "$TMP/ix0.elf" "$TMP/ix1.elf"
  (cd "$TMP" && timeout "$RUN_TIMEOUT" "$TMP/ix0.elf") > "$TMP/ix0.out" 2>/dev/null || fail "opt: expression-position baseline run failed"
  (cd "$TMP" && timeout "$RUN_TIMEOUT" "$TMP/ix1.elf") > "$TMP/ix1.out" 2>/dev/null || fail "opt: expression-position run failed"
  diff -q "$ix_gold" "$TMP/ix0.out" >/dev/null || fail "opt: expression-position baseline divergent (vs golden)"
  diff -q "$ix_gold" "$TMP/ix1.out" >/dev/null || fail "opt: expression-position output divergent (vs golden)"
  cmp -s "$TMP/ix0.elf" "$TMP/ix1.elf" && fail "opt: expression-position inlining is dead (identical bytes)"
  ix_c0=$(count_user_calls "$TMP/ix0.dump")
  ix_c1=$(count_user_calls "$TMP/ix1.dump")
  [ "$ix_c1" -eq $((ix_c0 - 4)) ] \
    || fail "opt: inlining priced not-exactly-four expression-position sites (default=$ix_c0 opt=$ix_c1)"
  # Negative control for the same pass: a recursive callee is declined. The
  # budget spent inside a recursion copies the body and removes no call (on
  # fib that measured as 11 call records becoming 12), so the walk admits no
  # body that calls anything. Here nothing must happen: the call records must
  # not move between modes. Bytes do move, from the fold and arithi passes, so
  # the countable claim is the count of calls and the printed value.
  ir_src="$ROOT/tests/compiler/inlr.sd"
  timeout "$COMPILE_TIMEOUT" "$NATIVE" "$ir_src" "$TMP/ir0.elf" lir $HOST_TARGET > "$TMP/ir0.dump" 2>/dev/null || status=$?
  timeout "$COMPILE_TIMEOUT" "$NATIVE" "$ir_src" "$TMP/ir1.elf" opt lir $HOST_TARGET > "$TMP/ir1.dump" 2>/dev/null || status=$?
  for b in "$TMP/ir0.elf" "$TMP/ir1.elf"; do sign_bin "$b" || fail "opt: codesign failed"; done
  chmod +x "$TMP/ir0.elf" "$TMP/ir1.elf"
  (cd "$TMP" && timeout "$RUN_TIMEOUT" "$TMP/ir0.elf") > "$TMP/ir0.out" 2>/dev/null || fail "opt: recursive-callee baseline run failed"
  (cd "$TMP" && timeout "$RUN_TIMEOUT" "$TMP/ir1.elf") > "$TMP/ir1.out" 2>/dev/null || fail "opt: recursive-callee run failed"
  echo 4 | diff -q - "$TMP/ir0.out" >/dev/null || fail "opt: recursive-callee baseline divergent"
  diff -q "$TMP/ir0.out" "$TMP/ir1.out" >/dev/null || fail "opt: recursive-callee output divergent (vs baseline)"
  ir_c0=$(grep -c '^call ' "$TMP/ir0.dump")
  ir_c1=$(grep -c '^call ' "$TMP/ir1.dump")
  [ "$ir_c1" -eq "$ir_c0" ] \
    || fail "opt: inlining touched a recursive callee (default=$ir_c0 opt=$ir_c1)"
  # Corpus sweep under opt: every positive fixture must keep its stdout and
  # exit status with the passes enabled (fold, frame, arithi, arg-mov, inlining).
  for name in "${corpus_names[@]}"; do
    timeout "$COMPILE_TIMEOUT" "$NATIVE" "$ROOT/tests/compiler/$name.sd" "$TMP/$name.opt.elf" opt $HOST_TARGET \
      2>"$TMP/$name.opt.err" \
      || { fail "$name: opt compile"; cat "$TMP/$name.opt.err"; continue; }
    sign_bin "$TMP/$name.opt.elf" || { fail "$name: codesign"; continue; }
    chmod +x "$TMP/$name.opt.elf"
    (cd "$TMP" && timeout "$RUN_TIMEOUT" "$TMP/$name.opt.elf") >"$TMP/$name.opt.got" 2>/dev/null
    rc_opt=$?
    [ "$rc_opt" -eq 0 ] || { fail "$name: opt run failed (rc=$rc_opt)"; continue; }
    diff -q "$ROOT/tests/compiler/goldens/$name.out" "$TMP/$name.opt.got" >/dev/null \
      || fail "$name: opt output divergent (vs golden)"
  done
  echo "compiler: Pillar B opt contract — fold+arithi+arg-mov live, inlining live at every expression position (four sites priced, budget one per name, recursive callee declined), frame pass live in both modes (deep recursion fits, the guard still fires), outputs equal in both modes, /0 stays runtime, corpus green under opt"
fi

if [ "$status" -ne 0 ]; then
  echo "compiler: FAIL"
  exit 1
fi
lir_note=""
if [ "$LIR_CAPABLE" = 1 ]; then lir_note=", LIR parity, opt contract"; fi
echo "compiler: ok (${#corpus_names[@]} targets vs reviewed goldens, ${#negative_cases[@]} negatives, container limits, globals, bytes, escapes, logic, loops, bits, params, paramstruct, retstruct, appendbytes, args, refparam, refnested, pushcall, mapbig, manyfn, manylocal, negative control${lir_note})"
