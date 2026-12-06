#!/usr/bin/env bash
# codegen_stori.sh — a literal byte value is written, not carried (docs/DEVELOPMENT.md,
# the P5 revision of 2026-11-18).
#
# `b[i] = 1` used to cost three instructions more than it needs: the value is
# materialised in rax, spilled with a push, and popped back into cl so that one byte
# can be stored. `movb $1,(%rdx,%rax,1)` is the same write in one instruction, and on
# `sieve` the two loops that do it execute 16.2 million stores -- 48,578,598
# instructions, 22.1% of the row, which is why the fold replaced the SSE2 widening in
# the plan.
#
# A fold of this kind is invisible to the answer: the program prints the same bytes
# whether or not the value went through a register, so a compiler that stopped folding
# would fail nothing but a slower benchmark. The byte counts are therefore the test,
# and the cases are the ones that pin the *condition* as much as the fold:
#   * `lit`, `var` and `mixed` are the same program in three shapes and must print the
#     same answer, so the fold is only allowed to change instructions, not meaning;
#   * `mixed` and `neg` are the negative controls -- a value that is a variable, a
#     call, or `0 - 1` (a subtraction the checker folds to nothing, not a literal)
#     stays on the round-trip path. Without them a compiler that folded everything, or
#     folded nothing, would pass;
#   * `edge` is the truncation claim: 255 and 0 written as immediates are the same
#     bytes the general path writes through cl;
#   * `param` shows the fold is independent of the bounds check -- a buffer passed to a
#     function keeps its bounds test (`§8.4`) and still loses the value round-trip;
#   * `loop` is the shape that matters: one source site, executed n times;
#   * `loopv` is the same site in a loop the vector fill cannot claim (the buffer's own
#     bound is 9 and the loop's is 5, so the run is not the whole buffer). Since P5
#     (docs/DEVELOPMENT.md, 2026-11-20) the two split: `loop` is a memset and no byte store
#     instruction survives it -- the row is 0/0 there and 1/0 on a compiler without the
#     fill -- while `loopv` keeps the folded store the pass was about. If the fill is ever
#     reverted, `loop` goes back to 1/0 and `loopv` is the redundant one.
#   * `arr` is the untouched neighbour: a fixed array stores eight-byte elements and
#     this pass does not claim it.
set -u
export LC_ALL=C

ROOT="$(cd "$(dirname "$0")/.." && pwd)"

TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT

status=0
fail() { echo "codegen_stori FAIL: $1" >&2; status=1; }
ok()   { echo "codegen_stori ok: $1"; }

[ -x "$ROOT/bootstrap/seed0" ] || make -C "$ROOT/bootstrap" seed0 >/dev/null 2>&1
NC_ERR="$TMPD/native.err"
NC_PATH="$(SEED_ROOT="$ROOT" "${SEED0:-$ROOT/bootstrap/seed0}" \
  "$ROOT/tools/seed/native_compiler.sd" 2>"$NC_ERR")" || true
NC_NOTE="$(cat "$NC_ERR")"
if [ -z "$NC_PATH" ] || [ ! -x "$NC_PATH" ]; then
  echo "codegen_stori FAIL: no native compiler to test (${NC_NOTE:-unknown})" >&2
  exit 1
fi
echo "codegen_stori: compiler: ${NC_NOTE:-built}"

# count_bytes <file> <hexpattern>: occurrences of a byte string in the ELF.
# 'c60402' is `movb $imm,(%rdx,%rax,1)` -- the fold. '880c02' is
# `mov [rdx+rax],cl` -- the round-trip store. Both addressings are the compiler's
# only byte-store shape through a base+index pair, and a compiler without the fold
# scores zero on the first pattern, which is what makes the counts mean something.
count_bytes() {
  od -An -v -tx1 "$1" | tr -d ' \n' | grep -o "$2" | wc -l | tr -d ' '
}

gen() {
  case "$1" in
    lit) cat <<SD
fn main() {
  let b = buffer(4);
  let v = 9;
  b[0] = 5;
  b[1] = 4;
  b[2] = 6;
  print(u8(b[0]) + u8(b[1]) + u8(b[2]) + v);
}
SD
;;
    var) cat <<SD
fn main() {
  let b = buffer(4);
  let v = 9;
  let x = 5;
  let y = 4;
  let z = 6;
  b[0] = x;
  b[1] = y;
  b[2] = z;
  print(u8(b[0]) + u8(b[1]) + u8(b[2]) + v);
}
SD
;;
    mixed) cat <<SD
fn main() {
  let b = buffer(4);
  let v = 9;
  b[0] = 1;
  b[1] = v;
  b[2] = 0;
  b[3] = v + 1;
  print(u8(b[0]) + u8(b[1]) + u8(b[2]) + u8(b[3]));
}
SD
;;
    edge) cat <<SD
fn main() {
  let b = buffer(3);
  b[0] = 255;
  b[1] = 0;
  b[2] = 128;
  print(u8(b[0]));
  print(u8(b[1]));
  print(u8(b[2]));
}
SD
;;
    neg) cat <<SD
fn eight() -> int { return 7; }
fn main() {
  let b = buffer(3);
  b[0] = 0 - 1;
  b[1] = 255;
  b[2] = eight();
  print(u8(b[0]) + u8(b[1]) + u8(b[2]));
}
SD
;;
    loop) cat <<SD
fn main() {
  let n = 5;
  let b = buffer(n);
  let i = 0;
  while i < n { b[i] = 1; i = i + 1; }
  let s = 0;
  let k = 0;
  while k < n { s = s + u8(b[k]); k = k + 1; }
  print(s);
}
SD
;;
    param) cat <<SD
fn fill(b: bytes) {
  b[0] = 5;
  b[1] = 7;
  print(u8(b[0]) + u8(b[1]));
}
fn main() {
  let x = buffer(4);
  fill(x);
}
SD
;;
    arr) cat <<SD
fn main() {
  let a = [0, 0, 0];
  let i = 0;
  while i < 3 { a[i] = 7; i = i + 1; }
  print(a[0] + a[1] + a[2]);
}
SD
;;
    loopv) cat <<SD
fn main() {
  let n = 5;
  let b = buffer(9);
  let i = 0;
  while i < n { b[i] = 1; i = i + 1; }
  let s = 0;
  let k = 0;
  while k < n { s = s + u8(b[k]); k = k + 1; }
  print(s);
}
SD
;;
    *) return 1 ;;
  esac
}

# <case> <folded> <round-trip> <answer...>
CASES="lit 3 0 24
var 0 3 24
mixed 2 2 20
edge 3 0 255 0 128
neg 1 2 517
loop 0 0 5
loopv 1 0 5
param 2 0 12
arr 0 0 21"

while read -r c want_f want_r want_rest; do
  [ -z "$c" ] && continue
  if ! gen "$c" > "$TMPD/$c.sd"; then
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
  nf=$(count_bytes "$TMPD/$c.elf" 'c60402')
  nr=$(count_bytes "$TMPD/$c.elf" '880c02')

  # 1. the answer: the fold may change bytes, never meaning.
  if [ "$rc" != 0 ]; then
    fail "$c: exited $rc: [$got]"
  elif [ "$got" != "$want_rest" ]; then
    fail "$c: answered [$got], want [$want_rest]"
  else
    ok "$c: answers $want_rest"
  fi
  # 2. the byte claim, in both directions: a literal folded and a non-literal left.
  if [ "$nf" = "$want_f" ] && [ "$nr" = "$want_r" ]; then
    if [ "$want_f" -gt 0 ] && [ "$want_r" -gt 0 ]; then
      ok "$c: $nf store(s) folded, $nr still carrying a value that is not a literal"
    elif [ "$want_f" -gt 0 ]; then
      ok "$c: all $nf literal store(s) folded, no value round-trip left"
    else
      ok "$c: $nr round-trip store(s) and nothing folded, as the shape requires"
    fi
  else
    fail "$c: folded $nf/$want_f, round-trip $nr/$want_r -- either the fold fired on a value that is not a literal, or it stopped firing on one that is"
  fi
done <<< "$CASES"

if [ "$status" -ne 0 ]; then
  exit 1
fi
echo "codegen_stori: ok (eight shapes of byte assignment: the literal ones lose three instructions apiece to an immediate store, the rest keep the round-trip, and every answer is the answer the round-trip writes)"
