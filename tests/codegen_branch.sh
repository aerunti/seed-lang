#!/usr/bin/env bash
# codegen_branch.sh — a comparison that only feeds a branch must not become a bool.
#
# The walker used to emit `setcc`/`movzx` into the accumulator and then
# `test rax,rax` / `je`, five
# instructions per test. The branch reads the flags `cmp` already set, so the
# emitted bytes must contain the compare and must NOT contain the setcc pair —
# and the cost of the change, when it regresses, is *silent*: the program still
# prints the right answer, only slower. That is exactly the kind of claim that
# needs a byte assertion rather than a timing.
#
# The negative control is the same source with the bool *stored* (`let b = i < 50`)
# where the value is used, so the setcc pair must appear: without it, a compiler
# that never fused anything would pass the first check by accident.
set -u
export LC_ALL=C

ROOT="$(cd "$(dirname "$0")/.." && pwd)"

TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT

status=0
fail() { echo "codegen_branch FAIL: $1" >&2; status=1; }
ok() { echo "codegen_branch ok: $1"; }

[ -x "$ROOT/bootstrap/seed0" ] || make -C "$ROOT/bootstrap" seed0 >/dev/null 2>&1
NC_ERR="$TMPD/native.err"
NC_PATH="$(SEED_ROOT="$ROOT" "${SEED0:-$ROOT/bootstrap/seed0}" \
  "$ROOT/tools/seed/native_compiler.sd" 2>"$NC_ERR")" || true
NC_NOTE="$(cat "$NC_ERR")"
if [ -z "$NC_PATH" ] || [ ! -x "$NC_PATH" ]; then
  echo "codegen_branch FAIL: no native compiler to test (${NC_NOTE:-unknown})" >&2
  exit 1
fi
echo "codegen_branch: compiler: ${NC_NOTE:-built}"

# count_bytes <file> <hexpattern>: occurrences of a byte string in the ELF.
count_bytes() {
  od -An -v -tx1 "$1" | tr -d ' \n' | grep -o "$2" | wc -l | tr -d ' '
}

write_fixture() { # <path> <stored-bool: 0|1>
  if [ "$2" = "1" ]; then
    cat > "$1" <<'SD'
fn main() {
  let i = 0;
  let s = 0;
  while i != 100 {
    let b = i < 50;
    if b {
      s = s + 1;
    }
    i = i + 1;
  }
  print(s);
}
SD
  else
    cat > "$1" <<'SD'
fn main() {
  let i = 0;
  let s = 0;
  while i != 100 {
    if i < 50 {
      s = s + 1;
    }
    i = i + 1;
  }
  print(s);
}
SD
  fi
}

# ---------------------------------------------------------------- the fixture
write_fixture "$TMPD/branch.sd" 0
if ! timeout 600 "$NC_PATH" "$TMPD/branch.sd" "$TMPD/branch.elf" 2>"$TMPD/err"; then
  fail "the fixture did not compile: $(tail -1 "$TMPD/err")"
else
  chmod +x "$TMPD/branch.elf"
  got="$(cd "$TMPD" && ./branch.elf)"
  [ "$got" = "50" ] && ok "the fused fixture answers 50" \
    || fail "the fused fixture answered [$got], want [50]"

  cmp_n=$(count_bytes "$TMPD/branch.elf" '4839d8')       # cmp rax, rbx
  setcc=$(count_bytes "$TMPD/branch.elf" '0f9[0-9a-f]c0') # setcc al

  [ "$cmp_n" -ge 2 ] && ok "the comparisons reach the bytes as cmp (cmp=$cmp_n)" \
    || fail "no cmp rax,rbx in the emitted bytes ($cmp_n): the fusion is gone"
  [ "$setcc" = "0" ] && ok "no setcc reaches the bytes for a branch-only comparison (setcc=0)" \
    || fail "$setcc setcc al in a program whose comparisons only feed branches: the bool is back"
  # `test rax,rax` is not asserted away: the runtime helpers carry it (22 sites in
  # this fixture), so its absence is not a property of the fusion. The setcc
  # count is, because a comparison whose value is never stored cannot need one.
fi

# ------------------------------------------------------- the negative control
write_fixture "$TMPD/stored.sd" 1
if ! timeout 600 "$NC_PATH" "$TMPD/stored.sd" "$TMPD/stored.elf" 2>"$TMPD/err2"; then
  fail "the control fixture did not compile: $(tail -1 "$TMPD/err2")"
else
  chmod +x "$TMPD/stored.elf"
  got="$(cd "$TMPD" && ./stored.elf)"
  [ "$got" = "50" ] || fail "the control fixture answered [$got], want [50]"
  setcc=$(count_bytes "$TMPD/stored.elf" '0f9[0-9a-f]c0')
  [ "$setcc" -ge 1 ] && ok "control: a stored bool still materialises a setcc (setcc=$setcc)" \
    || fail "control: a stored bool emitted no setcc, so the first check proves nothing"
fi

# ------------------------------------------------- immediate forms (default)
# `x + 1` must be one instruction, not movabs + push/pop + add: the immediate form
# moved into the default path on 2026-11-16 (DEVELOPMENT O4/D-D, first half), and the
# regression is silent in the same way -- same answer, four instructions.
cat > "$TMPD/imm.sd" <<'SD'
fn main() {
  let x = 40;
  let y = x + 1;
  print(y);
  print(3 * x);
  print(x / 4);
}
SD
if ! timeout 600 "$NC_PATH" "$TMPD/imm.sd" "$TMPD/imm.elf" lir >"$TMPD/imm.dump" 2>"$TMPD/err4"; then
  fail "the immediate fixture did not compile: $(tail -1 "$TMPD/err4")"
else
  # Two records: `x + 1` (literal on the right) and `3 * x` (literal on the left of
  # a commutative operator). `x / 4` takes the pow2 idiom instead, so three would
  # be too many. The runtime stubs carry their own `push acc` staging, so the
  # assertion is on the records, not on the pushes.
  arithi=$(grep -c "^arithi " "$TMPD/imm.dump")
  [ "$arithi" -ge 2 ] && ok "default mode emits immediate arithmetic (arithi=$arithi)" \
    || fail "default mode emitted $arithi arithi records: literal arithmetic is boxed again"
  chmod +x "$TMPD/imm.elf"
  got="$(cd "$TMPD" && ./imm.elf | tr '\n' ' ')"
  [ "$got" = "41 120 10 " ] && ok "the immediate fixture answers 41 120 10" \
    || fail "the immediate fixture answered [$got], want [41 120 10 ]"
fi

# ------------------------------------------------- loop rotation (bottom test)
# The condition of a `while` is emitted after the body and jumps back on success,
# so an iteration costs one branch. The dump records the order, which is what makes
# this checkable without timing: the body's `arithi` record must come before the
# condition's `cmp`.
# The body must contain a *recorded* operation: `s = s + 1` and `i = i + 1` both
# become raw `add [rbp+d], imm32` bytes by the increment peephole, so they are
# invisible in the dump and the order would look unchanged. A multiply by a literal
# goes through the immediate record.
cat > "$TMPD/rot.sd" <<'SD'
fn main() {
  let i = 0;
  let s = 1;
  while i != 3 {
    s = s * 2;
    i = i + 1;
  }
  print(s);
}
SD
if ! timeout 600 "$NC_PATH" "$TMPD/rot.sd" "$TMPD/rot.elf" lir >"$TMPD/rot.dump" 2>"$TMPD/err5"; then
  fail "the rotation fixture did not compile: $(tail -1 "$TMPD/err5")"
else
  a=$(grep -n "^arithi mul"  "$TMPD/rot.dump" | head -1 | cut -d: -f1)
  b=$(grep -n "^cmp "       "$TMPD/rot.dump" | head -1 | cut -d: -f1)
  if [ -z "$a" ] || [ -z "$b" ]; then
    fail "the rotation fixture lost its records (arithi=$a cmp=$b)"
  elif [ "$a" -lt "$b" ]; then
    ok "the loop body is emitted before its condition (rotated: arithi line $a < cmp line $b)"
  else
    fail "the condition is emitted before the body again (cmp line $b < arithi line $a): the jmp per iteration is back"
  fi
fi

# ------------------------------------------------- remainder-as-mask
# `x % C == 0` for a power-of-two C is `test rax, C-1`: no bias/shift sequence may
# appear for it. The control is the same remainder *stored*, where the six-instruction
# form is the only correct one.
cat > "$TMPD/mask.sd" <<'SD'
fn main() {
  let i = 0;
  let c = 0;
  while i < 4 {
    if i % 2 == 0 {
      c = c + 1;
    }
    i = i + 1;
  }
  print(c);
}
SD
cat > "$TMPD/maskctl.sd" <<'SD'
fn main() {
  let i = 5;
  let r = i % 2;
  print(r);
}
SD
if ! timeout 600 "$NC_PATH" "$TMPD/mask.sd" "$TMPD/mask.elf" 2>"$TMPD/err6"; then
  fail "the mask fixture did not compile: $(tail -1 "$TMPD/err6")"
else
  chmod +x "$TMPD/mask.elf"
  t=$(count_bytes "$TMPD/mask.elf" '48f7c0')     # test rax, imm32
  sar=$(count_bytes "$TMPD/mask.elf" '48c1fa3f') # sar rdx,63 (the bias sequence)
  [ "$t" -ge 1 ] && ok "a power-of-two remainder compared with 0 is a mask test (test=$t)" \
    || fail "no 'test rax,imm' in a program whose only remainder is compared with 0"
  [ "$sar" = "0" ] && ok "no bias sequence for the masked remainder (sar=0)" \
    || fail "$sar bias sequences where the mask test should have replaced them"
  got="$(cd "$TMPD" && ./mask.elf)"
  [ "$got" = "2" ] && ok "the mask fixture answers 2" || fail "the mask fixture answered [$got], want [2]"
fi
if ! timeout 600 "$NC_PATH" "$TMPD/maskctl.sd" "$TMPD/maskctl.elf" 2>"$TMPD/err7"; then
  fail "the mask control did not compile: $(tail -1 "$TMPD/err7")"
else
  chmod +x "$TMPD/maskctl.elf"
  sar=$(count_bytes "$TMPD/maskctl.elf" '48c1fa3f')
  [ "$sar" -ge 1 ] && ok "control: a stored remainder still uses the bias sequence (sar=$sar)" \
    || fail "control: a stored remainder emitted no bias sequence, so the mask check proves nothing"
  got="$(cd "$TMPD" && ./maskctl.elf)"
  [ "$got" = "1" ] && ok "the mask control answers 1 (-5 % 2 in spirit: 5 % 2)" \
    || fail "the mask control answered [$got], want [1]"
fi

# ------------------------------------------------- register-promoted loops (O1)
# A `while i < n` whose body makes no call keeps `i` in r13 and `n` in r12: the
# comparison becomes `cmp r13,r12` and both frame reads disappear, so the loop's own
# `mov rax,[rbp-<i>]` must be gone from the bytes. The control is the same loop with
# a call in the body (print), where promotion must not fire.
cat > "$TMPD/prom.sd" <<'SD'
fn main() {
  let i = 0;
  let n = 1000;
  let s = 0;
  while i < n {
    s = s + i;
    i = i + 1;
  }
  print(s);
}
SD
cat > "$TMPD/promctl.sd" <<'SD'
fn main() {
  let i = 0;
  let n = 3;
  let s = 0;
  while i < n {
    s = s + i;
    i = i + 1;
    print(i);
  }
}
SD
if ! timeout 600 "$NC_PATH" "$TMPD/prom.sd" "$TMPD/prom.elf" 2>"$TMPD/err8"; then
  fail "the promotion fixture did not compile: $(tail -1 "$TMPD/err8")"
else
  chmod +x "$TMPD/prom.elf"
  got="$(cd "$TMPD" && ./prom.elf)"
  [ "$got" = "499500" ] && ok "the promoted loop answers 499500" \
    || fail "the promoted loop answered [$got], want [499500]"
  c=$(count_bytes "$TMPD/prom.elf" '4d39e5')       # cmp r13, r12
  inc=$(count_bytes "$TMPD/prom.elf" '4981c5')     # add r13, imm32
  [ "$c" -ge 1 ] && ok "the promoted comparison is one cmp of two registers (cmp r13,r12=$c)" \
    || fail "no 'cmp r13,r12' in a loop whose bound is a local: promotion is gone"
  [ "$inc" -ge 1 ] && ok "the promoted increment stays in the register (add r13,imm=$inc)" \
    || fail "the promoted increment became a frame read-modify-write again"
fi
if ! timeout 600 "$NC_PATH" "$TMPD/promctl.sd" "$TMPD/promctl.elf" 2>"$TMPD/err9"; then
  fail "the promotion control did not compile: $(tail -1 "$TMPD/err9")"
else
  chmod +x "$TMPD/promctl.elf"
  # `print` is not an N_CALL in the AST but expands to syscall/helper code that uses
  # the copy registers, so a body containing it must not be promoted. The promoted
  # increment's byte pattern is the marker.
  inc=$(count_bytes "$TMPD/promctl.elf" '4981c5')
  [ "$inc" = "0" ] && ok "control: a body with print is not promoted (add r13,imm=0)" \
    || fail "control: a loop with print in its body was promoted anyway ($inc) -- the print path owns r12/r14/r15"
  got="$(cd "$TMPD" && ./promctl.elf | tr '\n' ' ')"
  [ "$got" = "1 2 3 " ] && ok "the promotion control answers 1 2 3" \
    || fail "the promotion control answered [$got], want [1 2 3 ]"
fi

# The second control (2026-11-20): a body with no call and no allocation but an unsafe
# block that holds `&n`. The pointer write lands in the frame slot r12 was loaded from,
# so a promoted test reads a bound the program already changed -- the loop below runs four
# times over a bound that says two. Found while asking the same question for the bounds
# guard and the constant-byte fill, both of which must refuse unsafe.
cat > "$TMPD/promunsafe.sd" <<'SD'
fn main() {
  let i = 0;
  let n = 4;
  let c = 0;
  while i < n {
    unsafe {
      let p: ptr int = &n;
      *p = *p - 1;
    }
    c = c + 1;
    i = i + 1;
  }
  print(c);
  print(n);
}
SD
if ! timeout 600 "$NC_PATH" "$TMPD/promunsafe.sd" "$TMPD/promunsafe.elf" 2>"$TMPD/err9b"; then
  fail "the unsafe-body promotion control did not compile: $(tail -1 "$TMPD/err9b")"
else
  chmod +x "$TMPD/promunsafe.elf"
  c=$(count_bytes "$TMPD/promunsafe.elf" '4d39e5')
  [ "$c" = "0" ] && ok "control: a body with an unsafe block is not promoted (cmp r13,r12=0)" \
    || fail "control: a loop whose body writes through a pointer was promoted ($c) -- the register copy hides the write"
  got="$(cd "$TMPD" && ./promunsafe.elf | tr '\n' ' ')"
  [ "$got" = "2 2 " ] && ok "the unsafe-body control answers 2 2, the bound the slot holds" \
    || fail "the unsafe-body control answered [$got], want [2 2 ] -- a cached bound that the pointer write never reached"
fi

# And the same hole one level out: the unsafe block wraps the loop, so no unsafe node is
# inside the body at all, while the pointer it takes to `n` is written through on every
# iteration. The veto that covers this cannot be about the body's shape -- it is the
# address of the promoted name anywhere in the function that ends the claim.
cat > "$TMPD/promalias.sd" <<'SD'
fn main() {
  let n = 4;
  let i = 0;
  let c = 0;
  unsafe {
    let p: ptr int = &n;
    while i < n { *p = *p - 1; c = c + 1; i = i + 1; }
  }
  print(c);
  print(n);
}
SD
if ! timeout 600 "$NC_PATH" "$TMPD/promalias.sd" "$TMPD/promalias.elf" 2>"$TMPD/err9c"; then
  fail "the wrapped-unsafe promotion control did not compile: $(tail -1 "$TMPD/err9c")"
else
  chmod +x "$TMPD/promalias.elf"
  c=$(count_bytes "$TMPD/promalias.elf" '4d39e5')
  [ "$c" = "0" ] && ok "control: a bound whose address the function takes is not promoted (cmp r13,r12=0)" \
    || fail "control: a loop over an aliased bound was promoted ($c) -- the pointer and the register disagree about n"
  got="$(cd "$TMPD" && ./promalias.elf | tr '\n' ' ')"
  [ "$got" = "2 2 " ] && ok "the aliased-bound control answers 2 2" \
    || fail "the aliased-bound control answered [$got], want [2 2 ]"
fi

# ------------------------------------------------- promoted bound as a literal
# `while value > 1` is the same shape with the bound in the instruction: the test
# must become `cmp r13, imm32`, not a materialised literal in a register.
cat > "$TMPD/promlit.sd" <<'SD'
fn steps(start: int) -> int {
  let v = start;
  let c = 0;
  while v > 1 {
    if v % 2 == 0 {
      v = v / 2;
    } else {
      v = 3 * v + 1;
    }
    c = c + 1;
  }
  return c;
}
fn main() {
  print(steps(27));
}
SD
if ! timeout 600 "$NC_PATH" "$TMPD/promlit.sd" "$TMPD/promlit.elf" 2>"$TMPD/err10"; then
  fail "the literal-bound fixture did not compile: $(tail -1 "$TMPD/err10")"
else
  chmod +x "$TMPD/promlit.elf"
  got="$(cd "$TMPD" && ./promlit.elf)"
  [ "$got" = "111" ] && ok "the literal-bound promoted loop answers 111 (collatz of 27)" \
    || fail "the literal-bound promoted loop answered [$got], want [111]"
  c=$(count_bytes "$TMPD/promlit.elf" '4981fd')     # cmp r13, imm32
  [ "$c" -ge 1 ] && ok "a literal bound is compared against the register (cmp r13,imm=$c)" \
    || fail "no 'cmp r13,imm32': the literal bound was materialised into a register again"
fi

# ------------------------------------------------- the bounds fact (O6)
# A `while i < n` whose guard proves `b[i]` in range emits no bounds test: the data
# pointer is one frame-relative load, and the compare-against-the-descriptor-length is
# gone. The regression is silent in both directions -- keep the test and the program is
# slower, lose it where the proof does not hold and the program is unsafe -- so the
# gate asserts the bytes, the answer, and the exit status of a program whose refusal is
# supposed to keep it alive.
cat > "$TMPD/bce.sd" <<'SD'
fn main() {
  let n = 200;
  let b = buffer(n);
  let i = 0;
  while i < n {
    b[i] = i;
    i = i + 1;
  }
  let s = 0;
  let k = 1;
  while k < n {
    s = s + u8(b[k]) + u8(b[k - 1]);
    k = k + 1;
  }
  print(s);
}
SD
if ! timeout 600 "$NC_PATH" "$TMPD/bce.sd" "$TMPD/bce.elf" 2>"$TMPD/err11"; then
  fail "the bounds-fact fixture did not compile: $(tail -1 "$TMPD/err11")"
else
  chmod +x "$TMPD/bce.elf"
  got="$(cd "$TMPD" && ./bce.elf)"
  # sum over k=1..199 of (b[k] + b[k-1]) = sum(1..199) + sum(0..198) = 19900 + 19701.
  [ "$got" = "39601" ] && ok "the proven loops answer 39601 (sum 1..199 plus sum 0..198)" \
    || fail "the proven loops answered [$got], want [39601]"
  t=$(count_bytes "$TMPD/bce.elf" '483b0172')     # cmp rax,[rcx]; jb
  f=$(count_bytes "$TMPD/bce.elf" '488b55')       # mov rdx,[rbp+disp8]
  [ "$t" = "0" ] && ok "a proven index emits no bounds test anywhere (cmp rax,rcx=0)" \
    || fail "$t bounds tests survived in a program whose guards prove every index: the fact is not reaching the emitter"
  [ "$f" -ge 1 ] && ok "the descriptor load folds to one frame-relative load (mov rdx,[rbp+d]=$f)" \
    || fail "no folded descriptor load: the address is staged through a register again"
fi

# The control the elimination must refuse: the step runs *before* the access, so the
# guard's value is not the indexed value. The test has to survive, and the program has
# to die -- that death is the check working, not a failure.
cat > "$TMPD/bcefirst.sd" <<'SD'
fn main() {
  let n = 200;
  let b = buffer(n);
  let i = 0;
  while i < n {
    i = i + 1;
    b[i] = 1;
  }
  print(0);
}
SD
if ! timeout 600 "$NC_PATH" "$TMPD/bcefirst.sd" "$TMPD/bcefirst.elf" 2>"$TMPD/err12"; then
  fail "the refused-step-first fixture did not compile: $(tail -1 "$TMPD/err12")"
else
  chmod +x "$TMPD/bcefirst.elf"
  out="$(cd "$TMPD" && ./bcefirst.elf 2>&1)"; rc=$?
  t=$(count_bytes "$TMPD/bcefirst.elf" '483b0172')
  [ "$t" -ge 1 ] && ok "an unproven index keeps its bounds test (cmp rax,rcx=$t)" \
    || fail "the bounds test vanished for an index the guard does not prove"
  [ "$rc" = "1" ] && ok "and the program dies on it, exit 1" \
    || fail "the refused fixture exited $rc, want 1: the check that survived is not the one that fires"
  case "$out" in *"index out of bounds"*) ok "and the surviving test is the one that fires" ;;
    *) fail "the refused fixture printed [$out], want the bounds panic" ;; esac
fi

# The second refusal: `let m = n; let b = buffer(m)` is provably fine and is refused
# because the analysis reasons about names. Both tests must stay.
cat > "$TMPD/bcname.sd" <<'SD'
fn main() {
  let n = 200;
  let m = n;
  let b = buffer(m);
  let i = 0;
  while i < n {
    b[i] = 1;
    i = i + 1;
  }
  let s = 0;
  let k = 0;
  while k < 28 {
    s = s + u8(b[k]);
    k = k + 1;
  }
  print(s);
}
SD
if ! timeout 600 "$NC_PATH" "$TMPD/bcname.sd" "$TMPD/bcname.elf" 2>"$TMPD/err13"; then
  fail "the name-mismatch fixture did not compile: $(tail -1 "$TMPD/err13")"
else
  chmod +x "$TMPD/bcname.elf"
  got="$(cd "$TMPD" && ./bcname.elf)"
  [ "$got" = "28" ] && ok "the name-mismatch fixture answers 28" \
    || fail "the name-mismatch fixture answered [$got], want [28]"
  t=$(count_bytes "$TMPD/bcname.elf" '483b0172')
  [ "$t" = "2" ] && ok "control: a buffer named after a different variable keeps both tests (cmp rax,rcx=2)" \
    || fail "the name-mismatch control emitted $t bounds tests, want 2 -- the first fixture's zero proves nothing"
fi

# ------------------------------------------ shared OR equality chain (default)
# Repeated alternatives against one local scalar should load the scalar once,
# then compare it with each immediate. Check both matching and non-matching
# values, and assert that all twelve comparisons use cmp-imm in both modes.
cat > "$TMPD/or_shared.sd" <<'SD'
fn main() {
  let a = 7;
  let b = 42;
  let c = 100;
  let d = 8;
  let result = 0;
  if a == 7 || a == 42 || a == 100 { result = result + 1; }
  if b == 7 || b == 42 || b == 100 { result = result + 1; }
  if c == 7 || c == 42 || c == 100 { result = result + 1; }
  if d == 7 || d == 42 || d == 100 { result = result + 10; }
  print(result);
}
SD
if ! timeout 600 "$NC_PATH" "$TMPD/or_shared.sd" "$TMPD/or_shared_default.elf" 2>"$TMPD/err14"; then
  fail "the default OR-chain fixture did not compile: $(tail -1 "$TMPD/err14")"
elif ! timeout 600 "$NC_PATH" "$TMPD/or_shared.sd" "$TMPD/or_shared_opt.elf" opt 2>"$TMPD/err15"; then
  fail "the opt OR-chain fixture did not compile: $(tail -1 "$TMPD/err15")"
else
  chmod +x "$TMPD/or_shared_default.elf" "$TMPD/or_shared_opt.elf"
  default_got="$(cd "$TMPD" && ./or_shared_default.elf)"
  opt_got="$(cd "$TMPD" && ./or_shared_opt.elf)"
  [ "$default_got" = "3" ] && [ "$opt_got" = "3" ] \
    && ok "shared OR equality keeps true/false results (default=$default_got opt=$opt_got)" \
    || fail "shared OR equality answered default=[$default_got] opt=[$opt_got], want 3"
  default_imm=$(count_bytes "$TMPD/or_shared_default.elf" '483d')
  imm_cmp=$(count_bytes "$TMPD/or_shared_opt.elf" '483d')
  [ "$default_imm" -ge 12 ] && [ "$imm_cmp" -ge 12 ] \
    && ok "both modes emit cmp-imm for four three-way chains (default=$default_imm opt=$imm_cmp)" \
    || fail "shared-variable alternatives emitted default=$default_imm opt=$imm_cmp cmp-imm instructions, want at least 12 each"
fi

# ------------------------------------------------- unsigned range compare
# x >= lo && x <= hi can be one unsigned compare after subtracting lo. The
# negative value ensures the transform still rejects values below lo.
cat > "$TMPD/range_cmp.sd" <<'SD'
fn main() {
  let x = 0;
  let result = 0;
  x = -1;
  if x >= 48 && x <= 57 { result = result + 100; }
  x = 47;
  if x >= 48 && x <= 57 { result = result + 100; }
  x = 48;
  if x >= 48 && x <= 57 { result = result + 1; }
  x = 57;
  if x >= 48 && x <= 57 { result = result + 1; }
  x = 58;
  if x >= 48 && x <= 57 { result = result + 100; }
  print(result);
}
SD
if ! timeout 600 "$NC_PATH" "$TMPD/range_cmp.sd" "$TMPD/range_cmp.elf" 2>"$TMPD/err16"; then
  fail "the unsigned-range fixture did not compile: $(tail -1 "$TMPD/err16")"
else
  chmod +x "$TMPD/range_cmp.elf"
  got="$(cd "$TMPD" && ./range_cmp.elf)"
  [ "$got" = "2" ] && ok "unsigned-range compare handles below, inside and above (answer=$got)" \
    || fail "unsigned-range compare answered [$got], want [2]"
  subn=$(count_bytes "$TMPD/range_cmp.elf" '482d30000000')
  cmpn=$(count_bytes "$TMPD/range_cmp.elf" '483d09000000')
  [ "$subn" -ge 5 ] && [ "$cmpn" -ge 5 ] \
    && ok "each range emits sub-lo plus cmp-width (sub=$subn cmp=$cmpn)" \
    || fail "range comparisons emitted sub=$subn cmp=$cmpn, want at least 5 each"
fi

if [ "$status" -ne 0 ]; then
  exit 1
fi
echo "codegen_branch: ok (branch-only comparisons stay in the flags, a stored bool still becomes one, literals travel as immediates, loops test at the bottom, power-of-two remainders compared with 0 are masks, hot loops keep their counter and bound in registers, and a guard that proves an index retires the bounds test -- while the two refusals keep theirs)"
