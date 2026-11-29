#!/bin/sh
# parallel_for.sh — N5.2 S4: `parallel for` runs its blocks on real threads.
#
# What is observable, and why these cases:
#
#   * every iteration runs EXACTLY once. The bodies get an array of per-index
#     counters: a lost or duplicated index shows up as a 0 or a 2, and that is
#     what a broken cursor (a plain `mov` instead of `lock xadd`) gives.
#   * the blocks run at the same time: two heavy iterations on the parallel loop
#     take about half the time of the same work in a plain `for`. A sequential
#     backend takes the full time.
#   * the results are the corpus's: 24_parallel_for and 28_par_matrix print what
#     their goldens say (the second one falls back to one flow -- its body nests a
#     loop, so its index would be shared; the checker rejects that shared write.
#
# Controls: the same work in a plain `for` must NOT speed up (so the speedup case
# is measuring the split and not the machine), and the counter case must stay red
# for a backend whose cursor is not atomic (checked by reading the built code).
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
. "$ROOT/tests/lib/prebuilt.sh"

N=$(nproc 2>/dev/null || echo 1)
if [ "$N" -lt 2 ]; then
  echo "parallel-for: FAIL — needs at least 2 CPUs to observe a speedup (have $N)" >&2
  exit 1
fi

if prebuilt_seedc; then
  echo "parallel-for: using prebuilt compiler"
else
  if ! cc -O2 -o "$TMP/seed0" "$ROOT"/bootstrap/*.c 2>"$TMP/cc.err"; then
    echo "parallel-for: FAIL — seed0 did not build" >&2
    sed 's/^/  /' "$TMP/cc.err" >&2
    exit 1
  fi
  if ! (cd "$ROOT" && timeout 1800 "$TMP/seed0" "$ROOT/compiler/seedc.sd" -- \
        "$ROOT/compiler/seedc.sd" "$TMP/seedc") 2>"$TMP/build.err"; then
    echo "parallel-for: FAIL — the compiler did not build" >&2
    sed 's/^/  /' "$TMP/build.err" >&2
    exit 1
  fi
  chmod +x "$TMP/seedc"
  echo "parallel-for: compiler from the cold chain"
fi

prog() {  # $1 = name
  cat >"$TMP/$1.sd"
  if ! "$TMP/seedc" "$TMP/$1.sd" "$TMP/$1.elf" 2>"$TMP/$1.err"; then
    echo "parallel-for: FAIL — $1 did not compile: $(cat "$TMP/$1.err")" >&2
    return 1
  fi
  chmod +x "$TMP/$1.elf"
}

best_ms() {
  local i t0 t1 ms best
  i=0
  best=999999
  while [ "$i" -lt 3 ]; do
    t0=$(date +%s%N)
    if ! timeout 120 "$1" >/dev/null 2>&1; then
      echo "parallel-for: FAIL — $1 did not run" >&2
      return 1
    fi
    t1=$(date +%s%N)
    ms=$(( (t1 - t0) / 1000000 ))
    if [ "$ms" -lt "$best" ]; then best=$ms; fi
    i=$((i + 1))
  done
  echo "$best"
}

# ---- every iteration exactly once -----------------------------------------
prog once <<'EOF' || exit 1
fn main() {
  let hits: [64]int = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
                       0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
                       0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
                       0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0];
  parallel for i in 0..64 {
    hits[i] = hits[i] + 1;
  }
  let bad = 0;
  for i in 0..64 {
    if hits[i] != 1 {
      bad = bad + 1;
    }
  }
  print(bad);
  print(mem_live());
}
EOF
out="$(timeout 30 "$TMP/once.elf" 2>&1)"; rc=$?
if [ "$rc" -ne 0 ] || [ "$out" != "0
0" ]; then
  echo "parallel-for: FAIL — 64 blocks did not each run exactly once (rc=$rc out=[$out])" >&2
  exit 1
fi
echo "parallel-for: 64 blocks each ran exactly once"

# ---- the blocks run at the same time --------------------------------------
# eight iterations: above PAR_MIN, so this really is the block path (a two-iteration
# loop now takes the one-flow path on purpose -- see the pessimization case below)
HEAVY='fn heavy(k: int) -> int {
  let s = 0;
  let i = 0;
  while i < 50000000 {
    s = s + i % 7;
    i = i + 1;
  }
  return s + k;
}
'
printf '%s\nfn main() {\n  let a: [8]int = [0, 0, 0, 0, 0, 0, 0, 0];\n  for i in 0..8 {\n    a[i] = heavy(i);\n  }\n  let t = 0;\n  for i in 0..8 {\n    t = t + a[i];\n  }\n  print(t);\n}\n' "$HEAVY" | prog plain || exit 1
printf '%s\nfn main() {\n  let a: [8]int = [0, 0, 0, 0, 0, 0, 0, 0];\n  parallel for i in 0..8 {\n    a[i] = heavy(i);\n  }\n  let t = 0;\n  for i in 0..8 {\n    t = t + a[i];\n  }\n  print(t);\n}\n' "$HEAVY" | prog par || exit 1

plain_ms=$(best_ms "$TMP/plain.elf") || exit 1
par_ms=$(best_ms "$TMP/par.elf") || exit 1
o1="$(timeout 60 "$TMP/plain.elf")"; o2="$(timeout 60 "$TMP/par.elf")"
if [ "$o1" != "$o2" ]; then
  echo "parallel-for: FAIL — the parallel loop printed [$o2], the plain loop [$o1]" >&2
  exit 1
fi
echo "parallel-for: plain ${plain_ms}ms, parallel ${par_ms}ms (both print $o1)"
if [ "$plain_ms" -lt 200 ]; then
  echo "parallel-for: FAIL — the baseline is too short to measure (${plain_ms}ms)" >&2
  exit 1
fi
if [ "$par_ms" -gt $((plain_ms * 70 / 100)) ]; then
  echo "parallel-for: FAIL — the blocks did not run at the same time:" >&2
  echo "  ${par_ms}ms parallel vs ${plain_ms}ms plain (want <= 70%)" >&2
  exit 1
fi
echo "parallel-for: the blocks ran at the same time"

# control: the plain loop is the same work in one flow, so the 70% cannot be a
# machine artifact. Its ratio against itself must be ~1, not 0.5.
plain2_ms=$(best_ms "$TMP/plain.elf") || exit 1
if [ "$plain2_ms" -lt $((plain_ms * 85 / 100)) ]; then
  echo "parallel-for: FAIL — a repeated plain measurement moved from ${plain_ms}ms to ${plain2_ms}ms: the timer is not stable" >&2
  exit 1
fi
echo "parallel-for: control — the plain loop stays at ${plain2_ms}ms"

# ---- the corpus's own cases ----------------------------------------------
for ex in 24_parallel_for 28_par_matrix; do
  want="$(cat "$ROOT/examples/$ex.out")"
  if ! "$TMP/seedc" "$ROOT/examples/$ex.sd" "$TMP/$ex.elf" >/dev/null 2>&1; then
    echo "parallel-for: FAIL — $ex did not compile" >&2
    exit 1
  fi
  chmod +x "$TMP/$ex.elf"
  got="$(timeout 30 "$TMP/$ex.elf" 2>&1)"
  if [ "$got" != "$want" ]; then
    echo "parallel-for: FAIL — $ex: got [$got] want [$want]" >&2
    exit 1
  fi
done
echo "parallel-for: 24_parallel_for and 28_par_matrix print their goldens"

# the cursor must be atomic: a plain store would race, and the exactness case
# above is the one that catches it. Here the emitted code is checked so a future
# edit that drops the lock is caught even when the timing hides it.
if ! "$TMP/seedc" "$TMP/par.sd" "$TMP/lock.elf" >/dev/null 2>&1; then
  echo "parallel-for: FAIL — could not rebuild the probe" >&2
  exit 1
fi
if ! od -A n -t x1 -v "$TMP/lock.elf" | tr -d ' \n' | grep -q 'f0480fc1'; then
  echo "parallel-for: FAIL — no lock xadd in the parallel loop's code: the index cursor is not atomic" >&2
  exit 1
fi
echo "parallel-for: control — the index cursor is a lock xadd"

# ---- small ranges are not a pessimization --------------------------------
# A block costs ~15us (clone + mmap + arena chunk), so a short loop must run in one
# flow. 2000 two-iteration parallel loops: 60ms with blocks, ~0 in one flow.
prog tiny <<'EOF'
fn main() {
  let a: [2]int = [0, 0];
  let r = 0;
  while r < 2000 {
    parallel for i in 0..2 {
      a[i] = i;
    }
    r = r + 1;
  }
  print(a[1]);
}
EOF
t0=$(date +%s%N)
out="$(timeout 120 "$TMP/tiny.elf" 2>&1)"; rc=$?
t1=$(date +%s%N)
tiny_ms=$(( (t1 - t0) / 1000000 ))
if [ "$rc" -ne 0 ] || [ "$out" != "1" ]; then
  echo "parallel-for: FAIL — the small-range probe printed [$out] (rc=$rc)" >&2
  exit 1
fi
if [ "$tiny_ms" -gt 30 ]; then
  echo "parallel-for: FAIL — 2000 small parallel loops cost ${tiny_ms}ms: they are" >&2
  echo "  cloning a block per iteration instead of running one flow (want <= 30ms)" >&2
  exit 1
fi
echo "parallel-for: 2000 small loops cost ${tiny_ms}ms (the caller runs them, no clone)"

# ---- the loop index survives calls that allocate --------------------------
# The index lives in r13 for the whole body. Nothing in the emitted code or the
# runtime uses r13 today; this case fixes that invariant: a body that allocates,
# formats and calls out still sees the right index for every block.
prog r13 <<'EOF'
fn work(k: int) -> int {
  let b = buffer(300);
  let s = str(k);
  return len(b) + len(s);
}

fn main() {
  let hits: [8]int = [0, 0, 0, 0, 0, 0, 0, 0];
  parallel for i in 0..8 {
    hits[i] = work(i) + i;
  }
  let sum = 0;
  for i in 0..8 {
    sum = sum + hits[i];
  }
  print(sum);
}
EOF
out="$(timeout 30 "$TMP/r13.elf" 2>&1)"; rc=$?
if [ "$rc" -ne 0 ] || [ "$out" != "2436" ]; then
  echo "parallel-for: FAIL — the index did not survive allocating calls: [$out] (rc=$rc)" >&2
  echo "  want 2436 (8*(300+1) + 0+..+7); a clobbered r13 shows up as a wrong index" >&2
  exit 1
fi
echo "parallel-for: the loop index survives calls that allocate and format"

# ---- a parallel loop inside a task is refused ----------------------------
# A task's arena is ONE 512 KiB chunk, so its blocks would carve 2 MiB of it. It
# used to panic at run time; the checker refuses it now (fail closed).
cat >"$TMP/nest.sd" <<'EOF'
fn work(n: int) -> int {
  let a: [4]int = [0, 0, 0, 0];
  parallel for i in 0..4 {
    a[i] = i + n;
  }
  return a[3];
}

fn main() {
  let t = spawn work(10);
  print(join(t));
}
EOF
if "$TMP/seedc" "$TMP/nest.sd" "$TMP/nest.elf" >"$TMP/nest.out" 2>&1; then
  echo "parallel-for: FAIL — a parallel loop inside a task was accepted:" >&2
  echo "  it panics at run time on the task's own chunk (that is how it was found)" >&2
  exit 1
fi
case "$(cat "$TMP/nest.out")" in
  *"has no arena"*) ;;
  *) echo "parallel-for: FAIL — wrong refusal for the nested case: $(cat "$TMP/nest.out")" >&2; exit 1 ;;
esac
echo "parallel-for: a parallel loop inside a task is refused"

# ...including when the loop is in a HELPER called from the task: the compile-time
# rule only sees a direct `spawn`, so the runtime guard must catch it -- and the
# answer must not depend on the range (a short loop skips the block path but has the
# same problem waiting for it).
cat >"$TMP/indirect.sd" <<'EOF'
fn helper(n: int) -> int {
  let a: [4]int = [0, 0, 0, 0];
  parallel for i in 0..3 {
    a[i] = i + n;
  }
  return a[3];
}

fn work(n: int) -> int {
  return helper(n);
}

fn main() {
  let t = spawn work(10);
  print(join(t));
}
EOF
if ! "$TMP/seedc" "$TMP/indirect.sd" "$TMP/indirect.elf" >"$TMP/ind.out" 2>&1; then
  echo "parallel-for: FAIL — the helper case must compile (only the direct case is" >&2
  echo "  refused statically) but it did not: $(cat "$TMP/ind.out")" >&2
  exit 1
fi
chmod +x "$TMP/indirect.elf"
out="$(timeout 30 "$TMP/indirect.elf" 2>&1)"; rc=$?
if [ "$rc" -eq 124 ]; then
  echo "parallel-for: FAIL — a parallel loop in a task's helper hung" >&2
  exit 1
fi
if [ "$rc" -eq 0 ]; then
  echo "parallel-for: FAIL — a parallel loop in a task's helper ran: $out" >&2
  exit 1
fi
case "$out" in
  *"has no arena"*) ;;
  *) echo "parallel-for: FAIL — wrong failure from the helper case: $out" >&2; exit 1 ;;
esac
echo "parallel-for: the same loop in a helper is caught at run time with the same message"

# ---- reduce: exact, and only through the accepted shape -------------------
# 4000 blocks folding into one variable. A plain add loses updates under contention
# and the sum would drift below 4000, so this is the case that pins the lock.
prog reduce <<'EOF' || exit 1
fn main() {
  let total = 0;
  parallel for k in 0..4000 reduce(total) {
    total = total + 1;
  }
  print(total);
}
EOF
i=0
while [ "$i" -lt 3 ]; do
  out="$(timeout 60 "$TMP/reduce.elf" 2>&1)"; rc=$?
  if [ "$rc" -ne 0 ] || [ "$out" != "4000" ]; then
    echo "parallel-for: FAIL - the reduction lost an update: [$out] (rc=$rc), want 4000" >&2
    exit 1
  fi
  i=$((i + 1))
done
if ! od -A n -t x1 -v "$TMP/reduce.elf" | tr -d ' \n' | grep -q 'f0480185'; then
  echo "parallel-for: FAIL - the reduction is not a lock add (plain adds race)" >&2
  exit 1
fi
echo "parallel-for: a 4000-iteration reduction is exact and folds with a lock add"

# the one accepted shape, and what it refuses
for bad in 'total = total * 2;' 'total = 1;' 'total = a[k] + total;'; do
  printf 'fn main() {\n  let a: [8]int = [0, 0, 0, 0, 0, 0, 0, 0];\n  let total = 0;\n  parallel for k in 0..8 reduce(total) {\n    %s\n  }\n  print(total);\n}\n' "$bad" >"$TMP/badred.sd"
  if "$TMP/seedc" "$TMP/badred.sd" "$TMP/badred.elf" >"$TMP/badred.out" 2>&1; then
    echo "parallel-for: FAIL - the reduction shape accepted '$bad'" >&2
    exit 1
  fi
  case "$(cat "$TMP/badred.out")" in
    *"is written only as"*) ;;
    *) echo "parallel-for: FAIL - wrong refusal for '$bad': $(cat "$TMP/badred.out")" >&2; exit 1 ;;
  esac
done
echo "parallel-for: a reduction write outside 'total = total + expr' is refused"

# a variable that is NOT declared as a reduction is still refused (the rule that
# keeps blocks independent did not move)
cat >"$TMP/nored.sd" <<'EOF2'
fn main() {
  let a: [8]int = [0, 0, 0, 0, 0, 0, 0, 0];
  let total = 0;
  parallel for k in 0..8 {
    total = total + a[k];
  }
  print(total);
}
EOF2
if "$TMP/seedc" "$TMP/nored.sd" "$TMP/nored.elf" >"$TMP/nored.out" 2>&1; then
  echo "parallel-for: FAIL - an outer variable was writable without 'reduce'" >&2
  exit 1
fi
# either message is a refusal of the same thing: the read rule fires first when the
# variable is read before it is written
case "$(cat "$TMP/nored.out")" in
  *"parallel loop cannot"*) ;;
  *) echo "parallel-for: FAIL - wrong refusal without reduce: $(cat "$TMP/nored.out")" >&2; exit 1 ;;
esac
echo "parallel-for: writing an outer variable without 'reduce' is still refused"

echo "parallel-for: ok (64 blocks once each; blocks overlap (${par_ms}ms vs ${plain_ms}ms); 24_parallel_for and 28_par_matrix unchanged; small ranges spawn no helpers (the caller works); the index survives allocating calls; a nested parallel loop is refused (directly and through a helper); the cursor is atomic; a reduction is exact and shape-checked)"
