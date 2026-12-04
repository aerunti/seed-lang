#!/usr/bin/env bash
# Task arena gate (N5.2 S1): a task allocates from its OWN arena, and that arena is
# a hard ceiling.
#
# Why this can be red: the allocator grows the arena by mmap when a request does not
# fit, so a "per-task arena" that inherits that behaviour is a comment, not a
# boundary. The desk therefore carries a growable word: 1 for the main arena, 0 for a
# task's chunk (512 KiB on bare metal and 8 MiB for Linux workers). A task that
# outgrows its chunk must fail closed with the existing message.
#
# The control disables that word (writes 1 instead of 0): the same 9 MiB task must
# then *succeed*, which is what proves the gate is testing the boundary and not
# something else.
set -u
set -o pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CC="${CC:-cc}"
if ! TMP="$(mktemp -d)"; then
  echo "task-arena: cannot create a temporary directory" >&2
  exit 1
fi
trap 'rm -rf "$TMP"' EXIT

build() { # build SRC_TREE OUT
  local src=$1 out=$2
  "$CC" -std=c11 -O2 -I "$src/bootstrap" "$src"/bootstrap/*.c -o "$TMP/seed0" \
    2>"$TMP/s0.err" || { echo "task-arena: FAIL — stage-0 build" >&2; sed 's/^/  /' "$TMP/s0.err" >&2; return 1; }
  ( cd "$src" && timeout 600 "$TMP/seed0" compiler/seedc.sd -- \
      compiler/seedc.sd "$out" ) 2>"$TMP/self.err" || {
      echo "task-arena: FAIL — seedc did not compile" >&2; sed 's/^/  /' "$TMP/self.err" >&2; return 1; }
  chmod +x "$out"
}

# run_task BYTES EXPECT  -> EXPECT is `ok` (must print the size and return to 0 live)
#                           or `oom` (must die with the memory message)
run_task() {
  local bytes=$1 expect=$2 out rc
  cat >"$TMP/t.sd" <<EOF
fn big(n: int) -> int {
  let b = buffer(n);
  return len(b);
}

fn main() {
  print(mem_live());
  let t = spawn big($bytes);
  print("main");
  print(join(t));
  print(mem_live());
}
EOF
  if ! "$COUNTED" "$TMP/t.sd" "$TMP/t.elf" 2>"$TMP/t.cc"; then
    echo "task-arena: FAIL — the $bytes-byte probe did not compile" >&2
    sed 's/^/  /' "$TMP/t.cc" >&2
    return 1
  fi
  chmod +x "$TMP/t.elf"
  out="$(timeout 10 "$TMP/t.elf" 2>&1)"; rc=$?
  if [ "$expect" = oom ]; then
    if [ "$rc" -eq 0 ]; then
      echo "task-arena: FAIL — a $bytes-byte task was accepted (its chunk limit is target-specific)" >&2
      printf '%s\n' "$out" | sed 's/^/  /' >&2
      return 1
    fi
    case "$out" in
      *"out of memory or invalid size"*) : ;;
      *) echo "task-arena: FAIL — a $bytes-byte task died with [$out]" >&2; return 1 ;;
    esac
  else
    if [ "$rc" -ne 0 ]; then
      echo "task-arena: FAIL — a $bytes-byte task failed (rc=$rc)" >&2
      printf '%s\n' "$out" | sed 's/^/  /' >&2
      return 1
    fi
    # mem_live must return to its pre-task value, and the task must have run.
    printf '%s\n' "$out" >"$TMP/out.txt"
    want="$(printf '0\nmain\n%s\n0' "$bytes")"
    got="$(cat "$TMP/out.txt")"
    if [ "$got" != "$want" ]; then
      echo "task-arena: FAIL — a $bytes-byte task printed [$got]" >&2
      echo "  want [$want]" >&2
      return 1
    fi
  fi
  return 0
}

# run_mem_case: the task's allocations are counted in ITS arena, not the caller's.
# Observable: inside the task mem_live is 400000, after it the caller is back to 0.
# A single global counter (the pre-S2 behaviour) shows 400000 in both places.
run_mem_case() {
  local out rc
  cat >"$TMP/m.sd" <<'EOF'
fn big(n: int) -> int {
  let b = buffer(n);
  print(mem_live());
  return len(b);
}

fn main() {
  print(mem_live());
  let t = spawn big(400000);
  print("main");
  print(join(t));
  print(mem_live());
}
EOF
  if ! "$COUNTED" "$TMP/m.sd" "$TMP/m.elf" 2>"$TMP/m.cc"; then
    echo "task-arena: FAIL — the counter probe did not compile" >&2
    sed 's/^/  /' "$TMP/m.cc" >&2
    return 1
  fi
  chmod +x "$TMP/m.elf"
  out="$(timeout 10 "$TMP/m.elf" 2>&1)"; rc=$?
  if [ "$rc" -ne 0 ]; then
    echo "task-arena: FAIL — the counter probe failed (rc=$rc)" >&2
    printf '%s\n' "$out" | sed 's/^/  /' >&2
    return 1
  fi
  local want got
  want="$(printf '0\nmain\n400000\n400000\n0')"
  got="$(printf '%s\n' "$out")"
  if [ "$got" != "$want" ]; then
    echo "task-arena: FAIL — per-arena counters: got [$got]" >&2
    echo "  want [$want]" >&2
    return 1
  fi
  return 0
}

echo "task-arena: building the compiler"
build "$ROOT" "$TMP/seedc" || exit 1
COUNTED="$TMP/seedc"

echo "task-arena: a task under its chunk runs and gives the memory back"
run_task 400000 ok || exit 1
echo "task-arena: a task over its chunk fails closed"
run_task 9000000 oom || exit 1

echo "task-arena: a task's counters are its own"
run_mem_case || exit 1

echo "task-arena: control — with the ceiling disabled the 9 MiB task must succeed"
mkdir -p "$TMP/mut/compiler"
cp -r "$ROOT/bootstrap" "$TMP/mut/bootstrap"
cp "$ROOT"/compiler/*.sd "$TMP/mut/compiler/"
# Replace the helper call with the equivalent Linux x86-64 store of 1, so this
# control changes only the task desk's growable word.
if ! MUTANT_DST="$TMP/mut/compiler/cg_io_tasks.sd" awk '
  BEGIN { dst = ENVIRON["MUTANT_DST"] }
  /\/\/ growable \(no mmap growth\)[[:space:]]*$/ && index($0, "desk_st_zero(ref em, 16)") {
    sub(/desk_st_zero\(ref em, 16\)/, "eb(ref em, 0x48); eb(ref em, 0xc7); eb(ref em, 0x44); eb(ref em, 0x24); eb(ref em, 16); e32(ref em, 1)")
    $0 = $0 " MUTANT"
    hits++
  }
  { print > dst }
  END {
    if (hits != 1) {
      print "mutation target not found exactly once" > "/dev/stderr"
      exit 1
    }
    if (close(dst) != 0) exit 1
  }
' "$ROOT/compiler/cg_io_tasks.sd"
then
  echo "task-arena: FAIL — could not write the mutant" >&2
  exit 1
fi
if cmp -s "$ROOT/compiler/cg_io_tasks.sd" "$TMP/mut/compiler/cg_io_tasks.sd"; then
  echo "task-arena: FAIL — the mutation did not apply (the control would prove nothing)" >&2
  exit 1
fi
build "$TMP/mut" "$TMP/seedc_mut" || exit 1
COUNTED="$TMP/seedc_mut"
if ! run_task 9000000 ok 2>"$TMP/ctrl.err"; then
  echo "task-arena: FAIL — the control still refused the over-chunk task: the gate is not testing the ceiling" >&2
  sed 's/^/  /' "$TMP/ctrl.err" >&2
  exit 1
fi
echo "task-arena: control 1 passed (the mutant lets the over-chunk task through)"

echo "task-arena: control 2 — a task whose live counter starts at 1 must fail the counter case"
mkdir -p "$TMP/mut2/compiler"
cp -r "$ROOT/bootstrap" "$TMP/mut2/bootstrap"
cp "$ROOT"/compiler/*.sd "$TMP/mut2/compiler/"
# The same store at offset 24 changes only the initial live counter.
if ! MUTANT_DST="$TMP/mut2/compiler/cg_io_tasks.sd" awk '
  BEGIN { dst = ENVIRON["MUTANT_DST"] }
  /\/\/ live[[:space:]]*$/ && index($0, "desk_st_zero(ref em, 24)") {
    sub(/desk_st_zero\(ref em, 24\)/, "eb(ref em, 0x48); eb(ref em, 0xc7); eb(ref em, 0x44); eb(ref em, 0x24); eb(ref em, 24); e32(ref em, 1)")
    $0 = $0 " MUTANT"
    hits++
  }
  { print > dst }
  END {
    if (hits != 1) {
      print "mutation target not found exactly once" > "/dev/stderr"
      exit 1
    }
    if (close(dst) != 0) exit 1
  }
' "$ROOT/compiler/cg_io_tasks.sd"
then
  echo "task-arena: FAIL — could not write the second mutant" >&2
  exit 1
fi
build "$TMP/mut2" "$TMP/seedc_mut2" || exit 1
COUNTED="$TMP/seedc_mut2"
if run_mem_case 2>/dev/null; then
  echo "task-arena: FAIL — the counter case passed with a task whose live starts at 1: it is not testing the counter" >&2
  exit 1
fi
echo "task-arena: ok2 (the counters are per arena: a task starting at live=1 fails the case)"
