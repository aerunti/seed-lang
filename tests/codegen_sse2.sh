#!/usr/bin/env bash
# codegen_sse2.sh — a loop that fills a buffer with one byte becomes a vector
# memset (docs/DEVELOPMENT.md, the P5 revision of 2026-11-20).
#
# `let b = buffer(n); let i = c; while i < n { b[i] = <literal>; i = i + 1; }`
# writes one constant byte to b[c..n] and to nothing else. O6 already removes the
# bounds test from that loop; it cannot remove the loop, which spends a load, an
# address, a store, a step and a branch — six instructions — on every byte of a
# value nobody is computing. The replacement is `movdqu` over the whole vectors
# plus a byte loop for the remainder, and the cases below are the shapes that
# decide whether the claim holds:
#   * `fill`, `start` and `exact` are the three ranges the analysis may describe
#     — from zero, from a literal, and lengths that are whole vectors;
#   * `small` and `odd` are the tail: fewer than one vector, and a run with a
#     remainder;
#   * `zero`, `startpast` and `maxstart` are the empty ranges. Those three also
#     carry the exit-value claim: a loop that ran leaves its index at the bound,
#     and a fill that wrote nothing leaves it at its start;
#   * `hi` is the broadcast: the pattern is `c*0x01010101` in all four words, and
#     0 and 255 are the ends of it;
#   * `big` is length and alignment together — 100003 bytes from index 4, which
#     is 6249 whole vectors and 15 tail bytes at a data pointer that is not
#     16-byte aligned. `movdqu` is why no mask is needed;
#   * the `no*` cases are the refusals. `novalue`, `nostride`, `noform` and
#     `other` are runs the shape does not describe; `nobound`, `nomatch` and
#     `huge` are the bound failing to be the buffer's own length, and `nomatch`
#     is the dangerous one — firing there writes n bytes into an 8-byte buffer;
#     `nowrite`, `noshadow` and `noreg` are scopes: a name that is written,
#     redeclared, or handed to a callee by reference is not the name the fill
#     reasons about. `norefbound` is why a ref argument needs its own test: the
#     callee moves the bound past the buffer's length, which today's bounds test
#     catches and a fill that trusted the equality of the two would not. The test
#     survives only because both passes refuse the shape -- this one and, since the
#     same day, the O6 guard, whose half of the finding is kept by the escape cases in
#     tests/codegen_bce.sh.
#     `overrun` is the same danger written out: a bound that outgrows the buffer
#     must still die on the bounds test the fill left alone. `callok` is the
#     counterweight — a call that touches none of the three names must not veto
#     the fill, or the pass would buy nothing on a real program.
# Every case checks the answer first and the bytes second. A compiler that
# vectorised everything fails the counts of the refusals; one that vectorised
# nothing fails the counts of the fills; one that gets a range wrong fails an
# answer, a length, or the panic.
set -u
export LC_ALL=C

ROOT="$(cd "$(dirname "$0")/.." && pwd)"

TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT

status=0
fail() { echo "codegen_sse2 FAIL: $1" >&2; status=1; }
ok()   { echo "codegen_sse2 ok: $1"; }

[ -x "$ROOT/bootstrap/seed0" ] || make -C "$ROOT/bootstrap" seed0 >/dev/null 2>&1
NC_ERR="$TMPD/native.err"
NC_PATH="$(SEED_ROOT="$ROOT" "${SEED0:-$ROOT/bootstrap/seed0}" \
  "$ROOT/tools/seed/native_compiler.sd" 2>"$NC_ERR")" || true
NC_NOTE="$(cat "$NC_ERR")"
if [ -z "$NC_PATH" ] || [ ! -x "$NC_PATH" ]; then
  echo "codegen_sse2 FAIL: no native compiler to test (${NC_NOTE:-unknown})" >&2
  exit 1
fi
echo "codegen_sse2: compiler: ${NC_NOTE:-built}"

# count_bytes <file> <hexpattern>: occurrences of a byte string in the ELF.
# 'f30f7f17' is `movdqu %xmm2,(%rdi)` — the vector store, one per emitted fill.
# 'c607??4883c701' is `movb $imm,(%rdi)` followed by `add $1,%rdi` — the tail
# loop of the same sequence; the pair is needed because a lone `movb
# $imm,(%rdi)` also occurs in the runtime's own byte writing. 'c60402' is
# `movb $imm,(%rdx,%rax,1)` — the byte loop a fill replaces.
#
# The two patterns below are the fill's *control flow*, and they are here because
# the store patterns alone were not enough. On 2026-11-20 the emitter wrote
# `cmp rax,rdi` (4839f8) where it meant `cmp rdi,rax` (4839c7): the entry test
# `jae tail` then fired on every count, the vector loop never executed once, and
# every byte pattern in this file still matched, every answer still printed, and
# the gate stayed green while the pass did nothing but replace a six-instruction
# loop with a four-instruction one. Opcode 39 /r takes its destination in rm, so
# the order is the whole claim: '4839c70f83' is the entry (`cmp rdi,rax` then
# `jae tail`, fall through to the vector body only while a whole vector remains)
# and '4839c70f82' is the back edge (`cmp rdi,rax` then `jb vec`).
count_bytes() {
  od -An -v -tx1 "$1" | tr -d ' \n' | grep -oE "$2" | wc -l | tr -d ' '
}

# cost_of <callgrind-dump> <address>: the Ir charged to one instruction address.
# An instruction that never executed is absent from a --dump-instr profile, so a
# missing line is a zero and not an error. The `seen` guard and the empty-address
# case are not decoration: a binary with no vector store has no address to look
# for, and comparing an unset address against an unset `want` matches the header
# lines and prints one of their fields as if it were a count.
cost_of() {
  awk -v want="$2" '
    want == "" { print 0; answered = 1; exit }
    { if ($1 ~ /^0x/) { a = strtonum($1); seen = 1 }
      else if ($1 ~ /^\+/ && seen) a += strtonum(substr($1, 2))
      if (seen && a == want + 0) { print $NF; answered = 1 } }
    END { if (!answered) print 0 }' "$1"
}

gen() {
  case "$1" in
    fill) cat <<SD
fn main() {
  let n = 1000;
  let b = buffer(n);
  let i = 0;
  while i < n { b[i] = 7; i = i + 1; }
  print(i);
  print(sum(b));
}
SD
;;
    start) cat <<SD
fn main() {
  let n = 10;
  let b = buffer(n);
  let i = 2;
  while i < n { b[i] = 1; i = i + 1; }
  print(i);
  print(u8(b[0]) + u8(b[1]));
  print(sum(b));
}
SD
;;
    exact) cat <<SD
fn main() {
  let n = 32;
  let b = buffer(n);
  let i = 0;
  while i < n { b[i] = 3; i = i + 1; }
  print(sum(b));
  let m = 16;
  let c = buffer(m);
  let j = 0;
  while j < m { c[j] = 5; j = j + 1; }
  print(sum(c));
}
SD
;;
    small) cat <<SD
fn main() {
  let n = 3;
  let b = buffer(n);
  let i = 0;
  while i < n { b[i] = 4; i = i + 1; }
  print(i);
  print(sum(b));
}
SD
;;
    odd) cat <<SD
fn main() {
  let n = 17;
  let b = buffer(n);
  let i = 1;
  while i < n { b[i] = 2; i = i + 1; }
  print(u8(b[0]));
  print(sum(b));
  print(i);
}
SD
;;
    zero) cat <<SD
fn main() {
  let n = 0;
  let b = buffer(n);
  let i = 0;
  while i < n { b[i] = 9; i = i + 1; }
  print(i);
  print(len(b));
}
SD
;;
    startpast) cat <<SD
fn main() {
  let n = 3;
  let b = buffer(n);
  let i = 5;
  while i < n { b[i] = 6; i = i + 1; }
  print(i);
  print(sum(b));
}
SD
;;
    maxstart) cat <<SD
fn main() {
  let n = 8;
  let b = buffer(n);
  let i = 2147483647;
  while i < n { b[i] = 1; i = i + 1; }
  print(i);
  print(sum(b));
}
SD
;;
    hi) cat <<SD
fn main() {
  let n = 20;
  let b = buffer(n);
  let i = 0;
  while i < n { b[i] = 255; i = i + 1; }
  print(u8(b[0]));
  print(u8(b[19]));
  let m = 18;
  let c = buffer(m);
  let j = 0;
  while j < m { c[j] = 0; j = j + 1; }
  print(u8(c[17]));
}
SD
;;
    big) cat <<SD
fn main() {
  let n = 100003;
  let b = buffer(n);
  let i = 4;
  while i < n { b[i] = 5; i = i + 1; }
  print(sum(b));
  print(u8(b[3]));
  print(u8(b[100002]));
  print(i);
}
SD
;;
    nested) cat <<SD
fn main() {
  let n = 40;
  let b = buffer(n);
  if n > 8 {
    let i = 0;
    while i < n { b[i] = 1; i = i + 1; }
    print(i);
  }
  print(sum(b));
}
SD
;;
    novalue) cat <<SD
fn main() {
  let n = 40;
  let b = buffer(n);
  let v = 3;
  let i = 0;
  while i < n { b[i] = v + 1; i = i + 1; }
  print(sum(b));
}
SD
;;
    nostride) cat <<SD
fn main() {
  let n = 40;
  let b = buffer(n);
  let i = 0;
  while i < n { b[i] = 1; i = i + 2; }
  print(sum(b));
}
SD
;;
    noform) cat <<SD
fn main() {
  let n = 40;
  let b = buffer(n);
  let s = 0;
  let i = 0;
  while i < n { b[i] = 1; s = s + i; i = i + 1; }
  print(sum(b));
  print(s);
}
SD
;;
    other) cat <<SD
fn main() {
  let n = 33;
  let a = buffer(n);
  let c = buffer(n);
  let i = 0;
  while i < n { a[i] = 2; c[i] = 3; i = i + 1; }
  print(sum(a));
  print(sum(c));
}
SD
;;
    nobound) cat <<SD
fn main() {
  let n = 40;
  let b = buffer(n);
  let i = 0;
  while i < len(b) { b[i] = 2; i = i + 1; }
  print(sum(b));
}
SD
;;
    nomatch) cat <<SD
fn main() {
  let m = 8;
  let n = 8;
  let b = buffer(m);
  let i = 0;
  while i < n { b[i] = 1; i = i + 1; }
  print(sum(b));
  print(i);
}
SD
;;
    huge) cat <<SD
fn main() {
  let n = 8;
  let b = buffer(n);
  let i = 3000000000;
  while i < n { b[i] = 1; i = i + 1; }
  print(i);
  print(sum(b));
}
SD
;;
    nowrite) cat <<SD
fn main() {
  let n = 8;
  let b = buffer(n);
  let i = 0;
  while i < n { b[i] = 1; i = i + 1; }
  n = 12;
  print(sum(b));
  print(n);
}
SD
;;
    noshadow) cat <<SD
fn main() {
  let n = 8;
  let b = buffer(n);
  let i = 0;
  while i < n { b[i] = 1; i = i + 1; }
  print(sum(b));
  if n > 4 {
    let b = buffer(3);
    b[0] = 4;
    print(u8(b[0]));
  }
}
SD
;;
    noreg) cat <<SD
fn touch(ref b: bytes) {
  print(len(b));
}
fn main() {
  let n = 20;
  let b = buffer(n);
  touch(ref b);
  let i = 0;
  while i < n { b[i] = 1; i = i + 1; }
  print(u8(b[0]));
  print(sum(b));
}
SD
;;
    norefbound) cat <<SD
fn bump(ref v: int) {
  v = v + 1;
}
fn main() {
  let n = 8;
  let b = buffer(n);
  bump(ref n);
  let i = 0;
  while i < n { b[i] = 1; i = i + 1; }
  print(i);
}
SD
;;
    callok) cat <<SD
fn main() {
  let n = 33;
  let b = buffer(n);
  print(n);
  let i = 0;
  while i < n { b[i] = 2; i = i + 1; }
  print(sum(b));
}
SD
;;
    overrun) cat <<SD
fn main() {
  let b = buffer(8);
  let n = 40;
  let i = 0;
  while i < n { b[i] = 1; i = i + 1; }
  print(i);
}
SD
;;
    *) return 1 ;;
  esac
}

# A buffer read back through the byte loop the pass leaves alone: the answer is
# the fill's content, not a claim about it.
PRELUDE='fn sum(b: bytes) -> int {
  let t = 0;
  let k = 0;
  while k < len(b) { t = t + u8(b[k]); k = k + 1; }
  return t;
}
'

# <case> <vectors> <tails> <byte-loops> <answer...>, or "-" for a program that
# has to die on the bounds test the pass refused to remove.
CASES="fill 1 1 0 1000 7000
start 1 1 0 10 0 8
exact 2 2 0 96 80
small 1 1 0 3 12
odd 1 1 0 0 32 17
zero 1 1 0 0 0
startpast 1 1 0 5 0
maxstart 1 1 0 2147483647 0
hi 2 2 0 255 255 0
big 1 1 0 499995 0 5 100003
nested 1 1 0 40 40
novalue 0 0 0 160
nostride 0 0 1 20
noform 0 0 1 40 780
other 0 0 2 66 99
nobound 0 0 1 80
nomatch 0 0 1 8 8
huge 0 0 1 3000000000 0
nowrite 0 0 1 8 12
noshadow 0 0 2 8 4
noreg 0 0 1 20 1 20
norefbound - - 1 DIES
callok 1 1 0 33 66
overrun - - 1 DIES"

n_fill=0
n_refuse=0
n_reach=0
while read -r c want_v want_t want_l want_rest; do
  [ -z "$c" ] && continue
  if ! { printf '%s\n' "$PRELUDE"; gen "$c"; } > "$TMPD/$c.sd"; then
    fail "$c: the case generator produced nothing"
    continue
  fi
  if ! timeout 600 "$NC_PATH" "$TMPD/$c.sd" "$TMPD/$c.elf" 2>"$TMPD/$c.cerr"; then
    fail "$c: did not compile: $(tail -1 "$TMPD/$c.cerr")"
    continue
  fi
  chmod +x "$TMPD/$c.elf"
  got=$(cd "$TMPD" && timeout 60 ./"$c.elf" 2>&1); rc=$?
  got=$(printf '%s' "$got" | tr '\n' ' ')
  nv=$(count_bytes "$TMPD/$c.elf" 'f30f7f17')
  nt=$(count_bytes "$TMPD/$c.elf" 'c607[0-9a-f]{2}4883c701')
  nl=$(count_bytes "$TMPD/$c.elf" 'c60402')
  nve=$(count_bytes "$TMPD/$c.elf" '4839c70f83')
  nvb=$(count_bytes "$TMPD/$c.elf" '4839c70f82')

  # 1. the answer: the fill may replace a loop, never a value, and a range it
  #    cannot prove must still reach the bounds test.
  if [ "$want_v" = "-" ]; then
    if [ "$rc" = 0 ]; then
      fail "$c: answered [$got] and exited 0; the out-of-range loop has to die on its bounds test"
    elif ! printf '%s' "$got" | grep -q 'index out of bounds'; then
      fail "$c: died on [$got], want the bounds message"
    else
      ok "$c: keeps its bounds test and dies on it, as the refusal promises"
    fi
  elif [ "$rc" != 0 ]; then
    fail "$c: exited $rc: [$got]"
  elif [ "$got" != "$want_rest" ]; then
    fail "$c: answered [$got], want [$want_rest]"
  else
    ok "$c: answers $want_rest"
  fi
  # 2. the byte claim, in both directions: the runs the analysis owns are
  #    vectorised once each, the runs it does not keep their loop.
  if [ "$want_v" = "-" ]; then want_v=0; want_t=0; fi
  if [ "$want_v" -gt 0 ]; then
    n_fill=$((n_fill + 1))
  else
    n_refuse=$((n_refuse + 1))
  fi
  if [ "$nv" = "$want_v" ] && [ "$nt" = "$want_t" ] && [ "$nl" = "$want_l" ] \
     && [ "$nve" = "$want_v" ] && [ "$nvb" = "$want_v" ]; then
    if [ "$want_v" -gt 0 ]; then
      ok "$c: $nv vector store(s), $nt tail loop(s), $nve entry test(s) and $nvb back edge(s), no byte loop left"
    else
      ok "$c: refused — $nl byte loop store(s), as the shape requires"
    fi
  else
    fail "$c: vector $nv/$want_v, tail $nt/$want_t, byte loop $nl/$want_l, entry $nve/$want_v, back edge $nvb/$want_v -- a fill whose two cmp rdi,rax tests are not both there is a fill that emits a movdqu it never reaches"
  fi
  # 3. the reachability claim, on the real machine code: the vector store must
  #    execute more often than the tail store, which is what says the bulk of the
  #    run went through the vector and not through a byte loop that merely shares
  #    the binary with one. Checked on `fill` (1000 bytes from index 0 = 62 whole
  #    vectors plus 8 tail bytes); a host without valgrind is reported, because an
  #    unverified reachability is exactly the hole this section was written for.
  if [ "$want_v" -gt 0 ] && [ "$c" = "fill" ]; then
    if command -v valgrind >/dev/null 2>&1; then
      (cd "$TMPD" && timeout 300 valgrind -q --tool=callgrind --dump-instr=yes \
        --callgrind-out-file="$TMPD/$c.cg" ./"$c.elf" >/dev/null 2>&1)
      va=$(objdump -d "$TMPD/$c.elf" | awk '/movdqu .*\(%rdi\)/{a=$1; sub(/:.*/,"",a); print strtonum("0x" a); exit}')
      ta=$(objdump -d "$TMPD/$c.elf" | awk '/movb .*\(%rdi\)/{a=$1; sub(/:.*/,"",a); print strtonum("0x" a); exit}')
      vc=$(cost_of "$TMPD/$c.cg" "$va"); tc=$(cost_of "$TMPD/$c.cg" "$ta")
      if [ "$vc" -gt "$tc" ] && [ "$vc" -gt 0 ]; then
        n_reach=$((n_reach + 1))
        ok "$c: the vector store executed $vc time(s) against $tc for the tail — the vector path is live, not just emitted"
      else
        fail "$c: vector store executed $vc, tail executed $tc — the fill writes its bytes one at a time and calls it vectorised"
      fi
    else
      fail "$c: no valgrind, so no proof that the emitted vector loop is reachable"
    fi
  fi
done <<< "$CASES"

if [ "$status" -ne 0 ]; then
  exit 1
fi
echo "codegen_sse2: ok ($n_fill fill ranges vectorised with their tail, their entry test and their back edge, one of them proved reachable on executed counts, empty range and exit value kept, and $n_refuse shapes refused to the loop they were)"
