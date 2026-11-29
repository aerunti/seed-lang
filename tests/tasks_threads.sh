#!/bin/sh
# tasks_threads.sh — N5.2 S3: a task is a real thread, and the gate can go red.
#
# What is observable from Seed, and why it is measured this way:
#
#   * "the task runs WHILE the spawner continues" cannot be shown with a shared
#     flag: a task function may not touch a mutable global (checker rule) and the
#     language has no synchronization primitive yet, so the handshake has to be
#     the wall clock: twice the work on two threads must take about half the time.
#     A deferred pool (the pre-S3 behaviour) takes the full time: the ratio is 1.
#   * "a task allocates in ITS OWN arena" is deterministic: four tasks asking for
#     400 KiB each. With one shared desk the second carve panics
#     ("out of memory or invalid size"), which is exactly how the first threaded
#     build failed.
#
# Controls (a speedup gate that cannot fail proves nothing):
#   * the same two halves done one after the other in one flow must NOT speed up;
#   * the arena case must still panic when the chunk is smaller than the request.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
. "$ROOT/tests/lib/prebuilt.sh"

N=$(nproc 2>/dev/null || echo 1)
if [ "$N" -lt 2 ]; then
  echo "tasks-threads: FAIL — needs at least 2 CPUs to observe a speedup (have $N)" >&2
  exit 1
fi

build() {
  if prebuilt_seedc; then
    return 0
  fi
  if ! cc -O2 -o "$TMP/seed0" "$ROOT"/bootstrap/*.c 2>"$TMP/cc.err"; then
    echo "tasks-threads: FAIL — seed0 did not build" >&2
    sed 's/^/  /' "$TMP/cc.err" >&2
    return 1
  fi
  if ! (cd "$ROOT" && timeout 1800 "$TMP/seed0" "$ROOT/compiler/seedc.sd" -- \
        "$ROOT/compiler/seedc.sd" "$TMP/seedc") 2>"$TMP/build.err"; then
    echo "tasks-threads: FAIL — the compiler did not build" >&2
    sed 's/^/  /' "$TMP/build.err" >&2
    return 1
  fi
  chmod +x "$TMP/seedc"
}

prog() {  # $1 = name, $2 = body
  cat >"$TMP/$1.sd"
  if ! "$TMP/seedc" "$TMP/$1.sd" "$TMP/$1.elf" 2>"$TMP/$1.err"; then
    echo "tasks-threads: FAIL — $1 did not compile: $(cat "$TMP/$1.err")" >&2
    return 1
  fi
  chmod +x "$TMP/$1.elf"
}

# best of three, in milliseconds
best_ms() {
  local i t0 t1 ms best
  i=0
  best=999999
  while [ "$i" -lt 3 ]; do
    t0=$(date +%s%N)
    if ! timeout 120 "$1" >/dev/null 2>&1; then
      echo "tasks-threads: FAIL — $1 did not run" >&2
      return 1
    fi
    t1=$(date +%s%N)
    ms=$(( (t1 - t0) / 1000000 ))
    if [ "$ms" -lt "$best" ]; then best=$ms; fi
    i=$((i + 1))
  done
  echo "$best"
}

build || exit 1
echo "tasks-threads: compiler ready"

WORK='fn work(n: int) -> int {
  let s = 0;
  let i = 0;
  while i < n {
    s = s + i % 7;
    i = i + 1;
  }
  return s;
}
'
printf '%s\nfn main() {\n  print(work(400000000));\n}\n' "$WORK" | prog base || exit 1
printf '%s\nfn main() {\n  let a = spawn work(200000000);\n  let b = spawn work(200000000);\n  print(join(a) + join(b));\n}\n' "$WORK" | prog split || exit 1
printf '%s\nfn main() {\n  print(work(200000000) + work(200000000));\n}\n' "$WORK" | prog seq || exit 1

base_ms=$(best_ms "$TMP/base.elf") || exit 1
seq_ms=$(best_ms "$TMP/seq.elf") || exit 1
split_ms=$(best_ms "$TMP/split.elf") || exit 1
echo "tasks-threads: base ${base_ms}ms, split ${split_ms}ms, sequential ${seq_ms}ms"

if [ "$base_ms" -lt 200 ]; then
  echo "tasks-threads: FAIL — the baseline is too short to measure (${base_ms}ms)" >&2
  exit 1
fi
# the two halves on two threads: about half the time. 70% leaves room for a busy
# machine but is far below the ~100% a deferred pool gives.
if [ "$split_ms" -gt $((base_ms * 70 / 100)) ]; then
  echo "tasks-threads: FAIL — two tasks did not run at the same time:" >&2
  echo "  ${split_ms}ms for two halves vs ${base_ms}ms for the whole (want <= 70%)" >&2
  exit 1
fi
echo "tasks-threads: two tasks ran at the same time (${split_ms}ms vs ${base_ms}ms)"

# control: the same work in one flow must NOT speed up
if [ "$seq_ms" -lt $((base_ms * 85 / 100)) ]; then
  echo "tasks-threads: FAIL — the sequential control was faster than the baseline:" >&2
  echo "  ${seq_ms}ms vs ${base_ms}ms: the measurement is not measuring the split" >&2
  exit 1
fi
echo "tasks-threads: control — sequential halves did not speed up (${seq_ms}ms)"

# ---- each task carves its own arena ---------------------------------------
cat >"$TMP/arenas.sd" <<'EOF'
fn big(n: int) -> int {
  let b = buffer(400000);
  print(mem_live());
  return len(b) + n;
}

fn main() {
  let a = spawn big(1);
  let b = spawn big(2);
  let c = spawn big(3);
  let d = spawn big(4);
  print(join(a));
  print(join(b));
  print(join(c));
  print(join(d));
  print(mem_live());
}
EOF
out="$(timeout 30 "$TMP/seedc" "$TMP/arenas.sd" "$TMP/arenas.elf" 2>&1)" || {
  echo "tasks-threads: FAIL — arenas probe did not compile: $out" >&2; exit 1; }
chmod +x "$TMP/arenas.elf"
out="$(timeout 30 "$TMP/arenas.elf" 2>&1)"; rc=$?
if [ "$rc" -ne 0 ]; then
  echo "tasks-threads: FAIL — four tasks did not get four arenas (rc=$rc): $out" >&2
  exit 1
fi
# the four task prints interleave with the joins, so compare as a multiset: the
# point is that each task saw ITS OWN 400 KiB and that the caller is back to 0
want="$(printf '0\n400000\n400000\n400000\n400000\n400001\n400002\n400003\n400004')"
got="$(printf '%s\n' "$out" | sort)"
if [ "$got" != "$want" ]; then
  echo "tasks-threads: FAIL — arenas: got [$got]" >&2
  echo "  want [$want]" >&2
  exit 1
fi
echo "tasks-threads: four tasks carve four arenas, mem_live back to 0"

# control: 400 KiB in a chunk smaller than that must still fail closed. The
# chunk is a build constant, so the control is a task asking for more than it.
cat >"$TMP/toobig.sd" <<'EOF'
fn big(n: int) -> int {
  let b = buffer(9000000);
  return len(b);
}

fn main() {
  let t = spawn big(1);
  print(join(t));
}
EOF
"$TMP/seedc" "$TMP/toobig.sd" "$TMP/toobig.elf" >/dev/null 2>&1 || {
  echo "tasks-threads: FAIL — the too-big probe did not compile" >&2; exit 1; }
chmod +x "$TMP/toobig.elf"
out="$(timeout 30 "$TMP/toobig.elf" 2>&1)"; rc=$?
if [ "$rc" -eq 0 ]; then
  echo "tasks-threads: FAIL — a task over its chunk succeeded: $out" >&2
  exit 1
fi
case "$out" in
  *"out of memory or invalid size"*) ;;
  *) echo "tasks-threads: FAIL — wrong failure for the too-big task: $out" >&2; exit 1 ;;
esac
echo "tasks-threads: control — a task over its chunk still fails closed"

# ---- a finished task gives its chunk back --------------------------------
# 2000 spawns in a loop: before S3b this died at ~500 with "out of memory or
# invalid size" (each task carved its initial segment and nothing returned it).
cat >"$TMP/reuse.sd" <<'EOF'
fn f(n: int) -> int {
  let b = buffer(1000);
  return len(b) + n;
}

fn main() {
  let i = 0;
  let s = 0;
  while i < 2000 {
    let t = spawn f(i);
    s = s + join(t);
    i = i + 1;
  }
  print(s);
  print(mem_live());
}
EOF
"$TMP/seedc" "$TMP/reuse.sd" "$TMP/reuse.elf" >/dev/null 2>&1 || {
  echo "tasks-threads: FAIL — the reuse probe did not compile" >&2; exit 1; }
chmod +x "$TMP/reuse.elf"
out="$(timeout 60 "$TMP/reuse.elf" 2>&1)"; rc=$?
if [ "$rc" -ne 0 ]; then
  echo "tasks-threads: FAIL — 2000 spawns in a loop did not finish (rc=$rc): $out" >&2
  exit 1
fi
if [ "$out" != "3999000
0" ]; then
  echo "tasks-threads: FAIL — 2000 spawns: got [$out]" >&2
  exit 1
fi
echo "tasks-threads: 2000 spawns in a loop reuse one chunk (3999000, mem_live 0)"

# A file handle transferred to a worker is moved from the parent frame and is
# closed by the worker's normal scope cleanup.
cat >"$TMP/spawn_file.sd" <<'EOF'
fn consume(f: file) -> int {
  close(f);
  return 23;
}
fn main() {
  let f = open("/dev/null", "w");
  let task = spawn consume(f);
  print(join(task));
}
EOF
"$TMP/seedc" "$TMP/spawn_file.sd" "$TMP/spawn_file.elf" >/dev/null 2>&1 || {
  echo "tasks-threads: FAIL — moving a file handle to a task did not compile" >&2
  exit 1
}
chmod +x "$TMP/spawn_file.elf"
out="$("$TMP/spawn_file.elf" 2>&1)" || {
  echo "tasks-threads: FAIL — moved file worker failed: $out" >&2; exit 1; }
if [ "$out" != "23" ]; then
  echo "tasks-threads: FAIL — moved file result: [$out]" >&2; exit 1
fi
echo "tasks-threads: file handles move into workers and close once"

# Spawned string parameters own a retained descriptor. Two workers can release
# the same dynamic string concurrently while the parent retains its reference.
cat >"$TMP/spawn_string.sd" <<'EOF'
fn measure(s: string) -> int { return len(s); }
fn main() {
  let value = "task" + " string";
  let first = spawn measure(value);
  let second = spawn measure(value);
  print(join(first) + join(second));
}
EOF
"$TMP/seedc" "$TMP/spawn_string.sd" "$TMP/spawn_string.elf" >/dev/null 2>&1 || {
  echo "tasks-threads: FAIL — copying a string into tasks did not compile" >&2
  exit 1
}
chmod +x "$TMP/spawn_string.elf"
out="$("$TMP/spawn_string.elf" 2>&1)" || {
  echo "tasks-threads: FAIL — spawned string worker failed: $out" >&2; exit 1; }
if [ "$out" != "22" ]; then
  echo "tasks-threads: FAIL — spawned string results: [$out]" >&2; exit 1
fi
echo "tasks-threads: dynamic strings are retained across concurrent workers"

# control: a value that escapes a task keeps its chunk, so the reuse above is not
# "everything is recycled". 26_spawn_buffer is that case and the corpus pins it;
# here the counter is the observable: 400 KiB returned still counts.
cat >"$TMP/escape.sd" <<'EOF'
fn fill(n: int) -> bytes {
  let b = buffer(n);
  return b;
}

fn main() {
  let t = spawn fill(400000);
  let b = join(t);
  print(len(b));
  print(mem_live());
}
EOF
"$TMP/seedc" "$TMP/escape.sd" "$TMP/escape.elf" >/dev/null 2>&1 || {
  echo "tasks-threads: FAIL — the escape probe did not compile" >&2; exit 1; }
chmod +x "$TMP/escape.elf"
out="$(timeout 60 "$TMP/escape.elf" 2>&1)"; rc=$?
if [ "$rc" -ne 0 ] || [ "$out" != "400000
400000" ]; then
  echo "tasks-threads: FAIL — a returned buffer must stay live and keep its chunk:" >&2
  echo "  rc=$rc out=[$out] (want 400000 / 400000)" >&2
  exit 1
fi
echo "tasks-threads: control — an escaped value keeps its chunk and stays counted"

# ---- a small task holds a small arena (S11: sized segments) --------------
# Every task here returns a 4-byte buffer, so its arena is never recycled (the value
# lives in it). With one 512 KiB chunk per task the arena ran out at ~500 of them
# ("out of memory or invalid size"); with sized segments the 64 KiB first class
# carries 1000 and the count stays honest. This is the case that measures the
# footprint rather than the speed.
cat >"$TMP/manyesc.sd" <<'EOF'
fn fill(n: int) -> bytes {
  let b = buffer(4);
  b[0] = 65;
  return b;
}

fn main() {
  let i = 0;
  let acc = 0;
  while i < 1000 {
    let t = spawn fill(i);
    let b = join(t);
    acc = acc + b[0];
    i = i + 1;
  }
  print(acc);
  print(mem_live());
}
EOF
"$TMP/seedc" "$TMP/manyesc.sd" "$TMP/manyesc.elf" >/dev/null 2>&1 || {
  echo "tasks-threads: FAIL — the escape-loop probe did not compile" >&2; exit 1; }
chmod +x "$TMP/manyesc.elf"
out="$(timeout 120 "$TMP/manyesc.elf" 2>&1)"; rc=$?
if [ "$rc" -ne 0 ] || [ "$out" != "65000
0" ]; then
  echo "tasks-threads: FAIL — 1000 tasks each returning a 4-byte buffer:" >&2
  echo "  rc=$rc out=[$out] (want 65000 / 0; the one-chunk arena died at ~500)" >&2
  exit 1
fi
echo "tasks-threads: 1000 escaped 4-byte results fit (a small task holds 64 KiB)"

# ---- a task that panics must not hang the joiner -------------------------
# Before S3b the panic message was printed and the joiner spun forever, because
# `exit` ends one thread: the gate could only see a timeout.
cat >"$TMP/panictask.sd" <<'EOF'
fn big(n: int) -> int {
  let b = buffer(9000000);
  return len(b);
}

fn main() {
  let t = spawn big(1);
  print(join(t));
}
EOF
"$TMP/seedc" "$TMP/panictask.sd" "$TMP/panictask.elf" >/dev/null 2>&1 || {
  echo "tasks-threads: FAIL — the panic probe did not compile" >&2; exit 1; }
chmod +x "$TMP/panictask.elf"
out="$(timeout 30 "$TMP/panictask.elf" 2>&1)"; rc=$?
if [ "$rc" -eq 124 ]; then
  echo "tasks-threads: FAIL — a panicking task hung the joiner (timeout)" >&2
  exit 1
fi
if [ "$rc" -eq 0 ]; then
  echo "tasks-threads: FAIL — the over-chunk task panicked but exited 0: $out" >&2
  exit 1
fi
case "$out" in
  *"out of memory or invalid size"*) ;;
  *) echo "tasks-threads: FAIL — wrong failure from the panicking task: $out" >&2; exit 1 ;;
esac
echo "tasks-threads: a panicking task ends the program instead of hanging the joiner"

# ---- nameless scoped tasks support bounded dispatch ---------------------
cat >"$TMP/pool.sd" <<'EOF'
fn work(n: int) -> int { return n + 1; }

fn enqueue_one() -> int {
  spawn work(100);
  return 0;
}

fn main() {
  let mark = task_mark();
  enqueue_one();
  if task_pending(mark) != 0 {
    die("callee did not join its scoped tasks before returning");
  }
  let i = 0;
  let total = 0;
  let peak = 0;
  while i < 10 {
    while task_pending(mark) >= 3 {
      total = total + task_join_last(mark);
    }
    spawn work(i);
    i = i + 1;
    if task_pending(mark) > peak { peak = task_pending(mark); }
  }
  while task_pending(mark) > 0 {
    total = total + task_join_last(mark);
  }
  print(total);
  print(peak);
  print(task_pending(mark));
}
EOF
if ! "$TMP/seedc" "$TMP/pool.sd" "$TMP/pool.elf" 2>"$TMP/pool.err"; then
  echo "tasks-threads: FAIL — bounded task dispatch did not compile: $(cat "$TMP/pool.err")" >&2
  exit 1
fi
chmod +x "$TMP/pool.elf"
out="$(timeout 30 "$TMP/pool.elf" 2>&1)" || {
  echo "tasks-threads: FAIL — bounded task dispatch failed: $out" >&2
  exit 1
}
if [ "$out" != "55
3
0" ]; then
  echo "tasks-threads: FAIL — bounded task dispatch got [$out] (want 55 / 3 / 0)" >&2
  exit 1
fi
echo "tasks-threads: nameless tasks drain at function exit and bounded dispatch caps pending work at 3"

cat >"$TMP/join-any.sd" <<'EOF'
fn work(delay_ms: int) -> int {
  let until = clock_monotonic_ms() + delay_ms;
  while clock_monotonic_ms() < until { }
  return delay_ms;
}
fn main() {
  let mark = task_mark();
  spawn work(10);
  spawn work(300);
  let first = task_join_any(mark);
  if first != 10 { die("join_any did not return the first completed task"); }
  if task_pending(mark) != 1 { die("join_any did not remove one completed task"); }
  let second = task_join_any(mark);
  if second != 300 { die("join_any returned the wrong remaining task"); }
  if task_pending(mark) != 0 { die("join_any did not drain the pool"); }
  if task_join_any(mark) != -1 { die("join_any empty sentinel mismatch"); }
  print("ok");
}
EOF
if ! "$TMP/seedc" "$TMP/join-any.sd" "$TMP/join-any.elf" \
     2>"$TMP/join-any.err"; then
  echo "tasks-threads: FAIL — task_join_any did not compile: $(cat "$TMP/join-any.err")" >&2
  exit 1
fi
chmod +x "$TMP/join-any.elf"
out="$(timeout 10 "$TMP/join-any.elf" 2>&1)" || {
  echo "tasks-threads: FAIL — task_join_any failed: $out" >&2
  exit 1
}
[ "$out" = "ok" ] || {
  echo "tasks-threads: FAIL — task_join_any returned [$out]" >&2
  exit 1
}
echo "tasks-threads: task_join_any reaps an early completion before a slower newest task"

cat >"$TMP/any-ready.sd" <<'EOF'
fn work() -> int {
  let until = clock_monotonic_ms() + 20;
  while clock_monotonic_ms() < until { }
  return 7;
}
fn main() {
  let mark = task_mark();
  if task_any_ready(mark) { die("new task was ready before it ran"); }
  spawn work();
  let until = clock_monotonic_ms() + 1000;
  while !task_any_ready(mark) && clock_monotonic_ms() < until { }
  if !task_any_ready(mark) { die("completed task was not reported ready"); }
  if task_join_any(mark) != 7 { die("ready task result mismatch"); }
  if task_any_ready(mark) { die("empty task range was reported ready"); }
  print("ok");
}
EOF
if ! "$TMP/seedc" "$TMP/any-ready.sd" "$TMP/any-ready.elf" \
     2>"$TMP/any-ready.err"; then
  echo "tasks-threads: FAIL — task_any_ready did not compile: $(cat "$TMP/any-ready.err")" >&2
  exit 1
fi
chmod +x "$TMP/any-ready.elf"
out="$(timeout 10 "$TMP/any-ready.elf" 2>&1)" || {
  echo "tasks-threads: FAIL — task_any_ready failed: $out" >&2
  exit 1
}
[ "$out" = "ok" ] || {
  echo "tasks-threads: FAIL — task_any_ready returned [$out]" >&2
  exit 1
}
echo "tasks-threads: task_any_ready detects completion without reaping"

cat >"$TMP/nested-pool.sd" <<'EOF'
fn leaf() -> int { return 1; }
fn nested() -> int {
  spawn leaf();
  return 1;
}
fn main() {
  let t = spawn nested();
  print(join(t));
}
EOF
if "$TMP/seedc" "$TMP/nested-pool.sd" "$TMP/nested-pool.elf" \
     >"$TMP/nested-pool.out" 2>&1; then
  echo "tasks-threads: FAIL — a task function accessed the shared scoped pool" >&2
  exit 1
fi
grep -q "cannot access the parent task pool" "$TMP/nested-pool.out" || {
  echo "tasks-threads: FAIL — missing nested task-pool diagnostic" >&2
  cat "$TMP/nested-pool.out" >&2
  exit 1
}
echo "tasks-threads: task functions are refused when they access the shared scoped pool"

echo "tasks-threads: ok (tasks overlap (${split_ms}ms vs ${base_ms}ms, sequential control ${seq_ms}ms); four arenas; 2000 spawn reuse; escaped values; panic handling; task ceiling; bounded nameless dispatch; join-any)"
