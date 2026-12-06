#!/usr/bin/env bash
# codegen_bce.sh — the bounds-fact elimination must not change what
# a program means.
#
# Every case here is compiled *twice*: once in the shape the analysis is allowed to prove
# (`let b = buffer(n)` under a `while i < n` guard), and once with the buffer allocated
# from a copy of the same value (`let m = n; let b = buffer(m)`), which the analysis
# refuses by design because it reasons about names and not about values. The two are the
# same program semantically -- a copy of a number cannot change a buffer's length -- so
# they must agree on stdout and on exit status, while the byte counts say which one lost
# its tests. A pass that changes an answer shows up here even if every byte assertion
# stays green.
#
# The cases are the ones a reviewer asks for: the offset form `B[V - c]` on both sides of
# its rule (c <= the proven lower bound, and c past it), a variable step and a start that
# is not a literal -- both proven, but only weakly -- two loops where the index really does
# reach the access below zero, a step that is not the body's last statement, a buffer
# reallocated inside the loop, a nested loop whose inner index the outer guard does not
# cover, a body that calls builtins, a shadowed induction variable, and a bound that
# arrives as a parameter rather than a `let`.
#
# The last section is not a pair: it is the same program plus one `f(ref x)` call, the
# form that hands a name to a callee without making an `&x` node. See the escape shapes
# below the case loop.
set -u
export LC_ALL=C

ROOT="$(cd "$(dirname "$0")/.." && pwd)"

TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT

status=0
fail() { echo "codegen_bce FAIL: $1" >&2; status=1; }
ok()   { echo "codegen_bce ok: $1"; }

[ -x "$ROOT/bootstrap/seed0" ] || make -C "$ROOT/bootstrap" seed0 >/dev/null 2>&1
NC_ERR="$TMPD/native.err"
NC_PATH="$(SEED_ROOT="$ROOT" "${SEED0:-$ROOT/bootstrap/seed0}" \
  "$ROOT/tools/seed/native_compiler.sd" 2>"$NC_ERR")" || true
NC_NOTE="$(cat "$NC_ERR")"
if [ -z "$NC_PATH" ] || [ ! -x "$NC_PATH" ]; then
  echo "codegen_bce FAIL: no native compiler to test (${NC_NOTE:-unknown})" >&2
  exit 1
fi
echo "codegen_bce: compiler: ${NC_NOTE:-built}"

# count_bytes <file> <hexpattern>: occurrences of a byte string in the ELF.
# '483b0172' is `cmp rax,[rcx]; jb` -- the bounds test. Every case writes or reads a
# buffer through an index, so a non-zero count means the test is there.
count_bytes() {
  od -An -v -tx1 "$1" | tr -d ' \n' | grep -o "$2" | wc -l | tr -d ' '
}

# gen <case> <provable:1|0>. With 0, buffer() is called with a copy of the guard's
# variable, which the analysis refuses; the program it compiles is the same program.
gen() {
  local c=$1 p=$2 nbuf
  if [ "$p" = "1" ]; then nbuf='  let b = buffer(n);'
  else nbuf='  let m = n;
  let b = buffer(m);'; fi
  case "$c" in
    basic) cat <<SD
fn main() {
  let n = 20;
$nbuf
  let i = 0;
  while i < n { b[i] = i * 2; i = i + 1; }
  let s = 0;
  let k = 0;
  while k < n { s = s + u8(b[k]); k = k + 1; }
  print(s);
}
SD
;;
    minus_ok) cat <<SD
fn main() {
  let n = 20;
$nbuf
  let i = 0;
  while i < n { b[i] = 1; i = i + 1; }
  let s = 0;
  let k = 3;
  while k < n { s = s + u8(b[k - 1]) + u8(b[k - 3]); k = k + 1; }
  print(s);
}
SD
;;
    minus_bad) cat <<SD
fn main() {
  let n = 20;
$nbuf
  let i = 0;
  while i < n { b[i] = 1; i = i + 1; }
  let s = 0;
  let k = 0;
  while k < n { s = s + u8(b[k - 1]); k = k + 1; }
  print(s);
}
SD
;;
    varstep) cat <<SD
fn main() {
  let n = 20;
$nbuf
  let p = 2;
  let i = 0;
  while i < n { b[i] = 3; i = i + p; }
  print(u8(b[4]));
}
SD
;;
    varinit) cat <<SD
fn main() {
  let n = 20;
$nbuf
  let p = 2;
  let i = p * 2;
  while i < n { b[i] = 1; i = i + p; }
  print(u8(b[4]));
}
SD
;;
    # The subtraction shape under a *weak* fact, and the one program in this file whose
    # expected result is a refusal rather than an elimination. `i` is the bottom of the
    # int range, so `i - 1` wraps to 2^63-1: positive, which is exactly what a register
    # sign test cannot reject, and above the length, which is what the length compare
    # would have caught. It died with a SIGSEGV for one revision (docs/DEVELOPMENT.md, the
    # P3 review of 2026-11-18); the weak fact now refuses `V - c` outright.
    wrapsub) cat <<SD
fn main() {
  let n = 20;
$nbuf
  let big = 4611686018427387904;
  let i = 0 - big - big;
  let p = 1;
  while i < n { b[i - 1] = 1; i = i + p; }
  print(0);
}
SD
;;
    neg_step) cat <<SD
fn main() {
  let n = 20;
$nbuf
  let p = 0 - 3;
  let i = 9;
  while i < n { b[i] = 1; i = i + p; }
  print(0);
}
SD
;;
    neg_init) cat <<SD
fn main() {
  let n = 20;
$nbuf
  let p = 2;
  let i = p - 6;
  while i < n { b[i] = 1; i = i + 1; }
  print(0);
}
SD
;;
    step_first) cat <<SD
fn main() {
  let n = 20;
$nbuf
  let i = 0;
  while i < n {
    i = i + 1;
    b[i] = 1;
  }
  print(0);
}
SD
;;
    realloc) cat <<SD
fn main() {
  let n = 20;
$nbuf
  let i = 0;
  while i < n {
    b[i] = 1;
    if i == 5 { b = buffer(10); }
    i = i + 1;
  }
  print(u8(b[2]));
}
SD
;;
    nested) cat <<SD
fn main() {
  let n = 20;
$nbuf
  let i = 0;
  while i < n {
    b[i] = i;
    let j = 0;
    while j < n {
      b[j] = b[j] + 1;
      j = j + 1;
    }
    i = i + 1;
  }
  let s = 0;
  let k = 0;
  while k < n { s = s + u8(b[k]); k = k + 1; }
  print(s);
}
SD
;;
    builtins) cat <<SD
fn main() {
  let n = 8;
$nbuf
  let i = 0;
  while i < n {
    b[i] = i * 3;
    print(u8(b[i]));
    i = i + 1;
  }
  print(len(b));
}
SD
;;
    shadow) cat <<SD
fn main() {
  let n = 20;
$nbuf
  let i = 0;
  while i < n { b[i] = 1; i = i + 1; }
  let s = 0;
  let j = 0;
  while j < n {
    s = s + u8(b[j]);
    if j == 5 { let i = 2; s = s + u8(b[i]); }
    j = j + 1;
  }
  print(s);
}
SD
;;
    param_bound) cat <<SD
fn fill(n: int) -> int {
$nbuf
  let i = 0;
  while i < n { b[i] = 1; i = i + 1; }
  let s = 0;
  let k = 0;
  while k < n { s = s + u8(b[k]); k = k + 1; }
  return s;
}
fn main() { print(fill(20)); }
SD
;;
    *) return 1 ;;
  esac
}

# <case> <tests when provable> <tests when refused> <answer>; an answer of PANIC means the
# program is genuinely out of range and both variants must die with the bounds message.
#
# varstep/varinit/neg_step/neg_init are the *weak* fact: the guard still proves the index
# below the length (one step, and the body's last statement, so the access reads the value
# the guard tested) but nothing proves it non-negative -- the step is a variable, or the
# start is not a literal. The length compare goes and a `test rax,rax`/`jns` stays, so the
# count of memory tests drops while a negative index still dies: neg_step and neg_init are
# the programs where the index really does reach the access below zero, which is the only
# way to show the register test is load-bearing and not decoration.
CASES="basic 0 2 380
minus_ok 0 3 34
minus_bad 1 2 PANIC
varstep 1 2 3
varinit 1 2 1
wrapsub 1 1 PANIC
neg_step 0 1 PANIC
neg_init 0 1 PANIC
step_first 1 1 PANIC
realloc 2 2 PANIC
nested 2 4 400
builtins 0 2 0 3 6 9 12 15 18 21 8
shadow 2 3 21
param_bound 0 2 20"

# '4885c079' is `test rax,rax` followed by a jns: the sign test a weak fact leaves behind.
# Asserted only for the cases whose fact is weak.
is_weak() {
  case "$1" in
    varstep|varinit|neg_step|neg_init) echo weak ;;
    *) echo "" ;;
  esac
}

n_cases=0
while read -r c t_elim t_ref want_rest; do
  [ -z "$c" ] && continue
  n_cases=$((n_cases + 1))
  want_tests_elim=$t_elim; want_tests_ref=$t_ref
  case "$c" in
    builtins) want="0 3 6 9 12 15 18 21 8" ;;
    *) want="$want_rest" ;;
  esac
  if ! gen "$c" 1 > "$TMPD/$c.sd"       || ! gen "$c" 0 > "$TMPD/${c}_ref.sd"; then
    fail "$c: the case generator produced nothing"
    continue
  fi
  if ! timeout 600 "$NC_PATH" "$TMPD/$c.sd" "$TMPD/$c.elf" 2>"$TMPD/$c.cerr"; then
    fail "$c: the provable variant did not compile: $(tail -1 "$TMPD/$c.cerr")"; continue
  fi
  if ! timeout 600 "$NC_PATH" "$TMPD/${c}_ref.sd" "$TMPD/${c}_ref.elf" 2>"$TMPD/$c.rerr"; then
    fail "$c: the refused variant did not compile: $(tail -1 "$TMPD/$c.rerr")"; continue
  fi
  chmod +x "$TMPD/$c.elf" "$TMPD/${c}_ref.elf"
  o1=$(cd "$TMPD" && ./"$c.elf" 2>&1); r1=$?
  o2=$(cd "$TMPD" && ./"${c}_ref.elf" 2>&1); r2=$?
  o1=$(printf '%s' "$o1" | tr '\n' ' '); o2=$(printf '%s' "$o2" | tr '\n' ' ')
  n1=$(count_bytes "$TMPD/$c.elf" '483b0172')
  n2=$(count_bytes "$TMPD/${c}_ref.elf" '483b0172')

  # 1. the differential claim: the same program, with and without the elimination.
  if [ "$o1" != "$o2" ] || [ "$r1" != "$r2" ]; then
    fail "$c: the elimination changed the program -- [$o1] exit $r1 against the refused [$o2] exit $r2"
  else
    ok "$c: the proven and the refused build agree ([$o1] exit $r1)"
  fi
  # 2. the absolute claim, so a case that silently stops meaning what it meant cannot
  #    pass by agreeing with itself.
  if [ "$want" = "PANIC" ]; then
    case "$o1" in
      *"index out of bounds"*)
        if [ "$r1" = "1" ]; then
          ok "$c: out of range, and the bounds test is what says so (exit 1)"
        else
          fail "$c: printed the bounds panic but exited $r1, want 1"
        fi ;;
      *) fail "$c: expected the bounds panic, got [$o1] exit $r1" ;;
    esac
  elif [ "$o1" = "$want" ]; then
    ok "$c: answers $want"
  else
    fail "$c: answered [$o1], want [$want]"
  fi
  # 3. the byte claim: the analysis proved this one and not that one.
  if [ "$n1" = "$want_tests_elim" ] && [ "$n2" = "$want_tests_ref" ]; then
    if [ "$n1" -lt "$n2" ]; then
      ok "$c: $((n2 - n1)) of $n2 tests removed where the guard proves the index ($n1 left), $n2 in the refused build"
    else
      ok "$c: $n1 tests in both, as expected for a shape the analysis refuses"
    fi
  else
    fail "$c: bounds tests $n1/$n2, want $want_tests_elim/$want_tests_ref -- either the elimination fired where it should refuse, or it stopped firing where it proved"
  fi
  # 4. where the fact is weak, the check that stays is the register one: each memory
  #    test that goes must come back as a sign test, not as nothing. Counted as a
  #    difference against the refused build because the compiler's own `test rax,rax`
  #    sequences -- the same in both -- are not what this claim is about.
  weak=$(is_weak "$c")
  if [ -n "$weak" ]; then
    ns=$(count_bytes "$TMPD/$c.elf" '4885c079')
    ns2=$(count_bytes "$TMPD/${c}_ref.elf" '4885c079')
    if [ $((ns - ns2)) = "$((n2 - n1))" ] && [ "$ns" -gt "$ns2" ]; then
      ok "$c: $((ns - ns2)) sign test(s) in place of the $((n2 - n1)) memory test(s) it replaced"
    else
      fail "$c: sign tests $ns against $ns2 in the refused build, with $((n2 - n1)) memory test(s) removed -- a weak fact must leave the register test, not nothing"
    fi
  fi
done <<< "$CASES"

# ---- the escape shapes (2026-11-20) ----------------------------------------
# The pairs above differ by the program; these differ by one statement that leaves the
# program's meaning alone -- and one that does not. The guard reasons about names, and a
# name reaches a callee without an `&`: `f(ref x)` is a bit in the call node's `ival`,
# which `bce_addr_uses` cannot see (an `&x` needs an unsafe block, and `bce_risky`
# already refuses those). A callee that assigns to that parameter writes the caller's
# own slot, so the equality the guard proved is stale by the time the access runs.
# Before the fix, refbound printed 420 and exited 0 -- a store at index 20 of a 20-byte
# buffer and a read of one element more than the buffer has, both silently accepted, the
# bounds test gone because the analysis had proven it. Now the guard refuses all three
# escapes: bound, index and buffer. refindex shows the veto is per name and not a sledge-
# hammer: the escaped index costs its own loop's test and leaves the other loop armed.
# refbufread's count of 2 is the two loops in main; the third test in that program lives
# in the callee's own body, where no guard of main's can reach, and the callee's print of
# the length is the first number of that case's answer. valuecall is the
# counterweight -- a by-value call passes a copy, nothing goes stale, and the elimination
# stays.
genesc() {
  case "$1" in
    refbound) cat <<SD
fn trim(ref v: int) { v = v + 1; }
fn main() {
  let n = 20;
  let b = buffer(n);
  trim(ref n);
  let i = 0;
  while i < n { b[i] = i * 2; i = i + 1; }
  let s = 0;
  let k = 0;
  while k < n { s = s + u8(b[k]); k = k + 1; }
  print(s);
}
SD
;;
    refindex) cat <<SD
fn trim(ref v: int) { v = v + 1; }
fn main() {
  let n = 20;
  let b = buffer(n);
  let i = 0;
  while i < n { b[i] = i * 2; i = i + 1; }
  trim(ref i);
  let s = 0;
  let k = 0;
  while k < n { s = s + u8(b[k]); k = k + 1; }
  print(s);
}
SD
;;
    refbufread) cat <<SD
fn touch(ref x: bytes) { print(len(x)); }
fn main() {
  let n = 20;
  let b = buffer(n);
  let i = 0;
  while i < n { b[i] = i * 2; i = i + 1; }
  let s = 0;
  let k = 0;
  while k < n { s = s + u8(b[k]); k = k + 1; }
  touch(ref b);
  print(s);
}
SD
;;
    valuecall) cat <<SD
fn peek(v: int) -> int { return v; }
fn main() {
  let n = 20;
  let b = buffer(n);
  let q = peek(n);
  let i = 0;
  while i < n { b[i] = i * 2; i = i + 1; }
  let s = 0;
  let k = 0;
  while k < n { s = s + u8(b[k]); k = k + 1; }
  print(s + q - 20);
}
SD
;;
  esac
}

ESC="refbound 2 PANIC
refindex 1 380
refbufread 2 20 380
valuecall 0 380"
n_esc=0
while read -r c t_esc want_rest; do
  [ -z "$c" ] && continue
  n_esc=$((n_esc + 1))
  if ! genesc "$c" > "$TMPD/esc_$c.sd"; then
    fail "$c: the escape generator produced nothing"; continue
  fi
  if ! timeout 600 "$NC_PATH" "$TMPD/esc_$c.sd" "$TMPD/esc_$c.elf" 2>"$TMPD/esc_$c.cerr"; then
    fail "$c: did not compile: $(tail -1 "$TMPD/esc_$c.cerr")"; continue
  fi
  chmod +x "$TMPD/esc_$c.elf"
  eo=$(cd "$TMPD" && timeout 60 ./"esc_$c.elf" 2>&1); er=$?
  eo=$(printf '%s' "$eo" | tr '\n' ' ')
  en=$(count_bytes "$TMPD/esc_$c.elf" '483b0172')
  if [ "$want_rest" = "PANIC" ]; then
    case "$eo" in
      *"index out of bounds"*)
        if [ "$er" = "1" ]; then
          ok "$c: the escaped bound moved past the buffer and the bounds test is what says so (exit 1)"
        else
          fail "$c: printed the bounds panic but exited $er, want 1"
        fi ;;
      *) fail "$c: expected the bounds panic, got [$eo] exit $er -- an escape the guard still believed" ;;
    esac
  elif [ "$eo" = "$want_rest" ]; then
    ok "$c: answers $want_rest with the escape in place"
  else
    fail "$c: answered [$eo] exit $er, want [$want_rest]"
  fi
  if [ "$en" = "$t_esc" ]; then
    ok "$c: $en bounds test(s) left, as the veto promises"
  else
    fail "$c: $en bounds test(s), want $t_esc -- the guard fired through an escape, or refused a shape it may prove"
  fi
done <<< "$ESC"

if [ "$status" -ne 0 ]; then
  exit 1
fi
# The count is computed from the table rather than spelled out: it had already fallen
# behind (the line said thirteen with fourteen cases listed once `wrapsub` was added), and
# a summary line that overstates what a gate covers is worse than one that says nothing.
echo "codegen_bce: ok ($n_cases buffer-and-guard shapes compiled both proven and refused with equal results; $n_esc programs whose fact leaves through a ref parameter keep their tests)"
