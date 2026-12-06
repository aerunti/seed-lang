#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0
export LC_ALL=C
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/task-allocator.XXXXXXXX")"
trap 'rc=$?; if [ "$rc" -eq 0 ]; then rm -rf -- "$TMP"; else printf "task-allocator: failure artifacts: %s\n" "$TMP" >&2; fi' EXIT
fail() { printf 'task-allocator: FAIL %s\n' "$*" >&2; exit 1; }
SEEDC_NATIVE="${SEEDC_NATIVE:-$ROOT/.build/seedc-native}"
[ -x "$ROOT/bootstrap/seed0" ] || make -C "$ROOT/bootstrap" seed0 >/dev/null 2>&1
NC_ERR="$TMP/native.err"
NC_PATH="$(SEED_ROOT="$ROOT" "${SEED0:-$ROOT/bootstrap/seed0}" \
  "$ROOT/tools/seed/native_compiler.sd" 2>"$NC_ERR")" || true
NC_NOTE="$(cat "$NC_ERR")"
[ -n "$NC_PATH" ] && [ -x "$NC_PATH" ] \
  || fail "cached native compiler unavailable: ${NC_NOTE:-unknown}"
cp -- "$NC_PATH" "$TMP/native"
mkdir -p "$TMP/base"
cp "$ROOT"/compiler/*.sd "$TMP/base/"

cat > "$TMP/hook.sd" <<'SD'
  if node.name == "allocator_probe" {
    lower_push(ref em, REG_DIV);
    emit_expr(ref em, get(ref kids, 0), ref nodes, ref slots, ref labels,
              ref patches, ref flabels, rt, ref next_slot);
    lower_mov(ref em, REG_ARG0, REG_ACC);
    lower_push(ref em, REG_ARG0);
    let pi = 0;
    while pi < 6 {
      let preg = 6;
      if pi == 1 { preg = 2; }
      if pi >= 2 { preg = pi + 6; }
      lower_movi(ref em, preg, 101 + pi, 1);
      pi = pi + 1;
    }
    pcall(ref em, ref patches, g_rt_alloc);
    lower_push(ref em, REG_ACC);
    lower_movi(ref em, REG_DIV, 0, 1);
    pi = 0;
    let pbit = 1;
    while pi < 6 {
      let preg = 6;
      if pi == 1 { preg = 2; }
      if pi >= 2 { preg = pi + 6; }
      let preserved = nlabel(ref labels);
      lower_movi(ref em, REG_ACC, 101 + pi, 1);
      let rex = 0x48;
      if preg >= 8 { rex = 0x49; }
      eb(ref em, rex); eb(ref em, 0x39); eb(ref em, 0xc0 + preg % 8);
      pjcc(ref em, ref patches, 0x84, preserved);
      eb(ref em, 0x48); eb(ref em, 0x81); eb(ref em, 0xcb); e32(ref em, pbit);
      bindl(ref em, ref labels, preserved);
      pi = pi + 1;
      pbit = pbit * 2;
    }
    let request_ok = nlabel(ref labels);
    eb(ref em, 0x48); eb(ref em, 0x8b); eb(ref em, 0x44); eb(ref em, 0x24); eb(ref em, 8);
    eb(ref em, 0x48); eb(ref em, 0x39); eb(ref em, 0xc7);
    pjcc(ref em, ref patches, 0x84, request_ok);
    eb(ref em, 0x48); eb(ref em, 0x81); eb(ref em, 0xcb); e32(ref em, 64);
    bindl(ref em, ref labels, request_ok);
    lower_pop(ref em, REG_ACC);
    let bad_base = nlabel(ref labels);
    let probe_done = nlabel(ref labels);
    eb(ref em, 0x48); eb(ref em, 0x85); eb(ref em, 0xc0);
    pjcc(ref em, ref patches, 0x8e, bad_base);
    emit_desk_load(ref em, ref patches, 0x48, 0x0d);
    eb(ref em, 0x48); eb(ref em, 0x8b); eb(ref em, 0x51); eb(ref em, 72);
    eb(ref em, 0x48); eb(ref em, 0x83); eb(ref em, 0xc2); eb(ref em, 16);
    eb(ref em, 0x48); eb(ref em, 0x39); eb(ref em, 0xd0);
    pjcc(ref em, ref patches, 0x82, bad_base);
    lower_mov(ref em, REG_RDX, REG_ACC);
    eb(ref em, 0x48); eb(ref em, 0x03); eb(ref em, 0x14); eb(ref em, 0x24);
    pjcc(ref em, ref patches, 0x82, bad_base);
    eb(ref em, 0x48); eb(ref em, 0x3b); eb(ref em, 0x51); eb(ref em, 8);
    pjcc(ref em, ref patches, 0x87, bad_base);
    eb(ref em, 0x48); eb(ref em, 0x3b); eb(ref em, 0x11);
    pjcc(ref em, ref patches, 0x85, bad_base);
    pjmp(ref em, ref patches, probe_done);
    bindl(ref em, ref labels, bad_base);
    eb(ref em, 0x48); eb(ref em, 0x81); eb(ref em, 0xcb); e32(ref em, 128);
    bindl(ref em, ref labels, probe_done);
    lower_pop(ref em, REG_ARG0);
    lower_mov(ref em, REG_ACC, REG_DIV);
    lower_pop(ref em, REG_DIV);
    return;
  }
  if node.name == "free_segments" {
    let locked = nlabel(ref labels);
    let bad_link = nlabel(ref labels);
    let bad_size = nlabel(ref labels);
    let cycle = nlabel(ref labels);
    let walk = nlabel(ref labels);
    let finished = nlabel(ref labels);
    emit_desk_load(ref em, ref patches, 0x4c, 0x05);
    eb(ref em, 0x49); eb(ref em, 0x83); eb(ref em, 0x78); eb(ref em, 40); eb(ref em, 0);
    pjcc(ref em, ref patches, 0x85, locked);
    lower_movi(ref em, REG_ACC, 0, 1);
    eb(ref em, 0x49); eb(ref em, 0x8b); eb(ref em, 0x48); eb(ref em, 48);
    bindl(ref em, ref labels, walk);
    eb(ref em, 0x48); eb(ref em, 0x85); eb(ref em, 0xc9);
    pjcc(ref em, ref patches, 0x84, finished);
    pjcc(ref em, ref patches, 0x88, bad_link);
    eb(ref em, 0x48); eb(ref em, 0x83); eb(ref em, 0xf8); eb(ref em, 64);
    pjcc(ref em, ref patches, 0x83, cycle);
    lower_mov(ref em, REG_RDX, REG_IDX);
    eb(ref em, 0x48); eb(ref em, 0x83); eb(ref em, 0xc2); eb(ref em, 16);
    pjcc(ref em, ref patches, 0x82, bad_link);
    eb(ref em, 0x49); eb(ref em, 0x3b); eb(ref em, 0x10);
    pjcc(ref em, ref patches, 0x87, bad_link);
    eb(ref em, 0x48); eb(ref em, 0x8b); eb(ref em, 0x51); eb(ref em, 8);
    eb(ref em, 0x48); eb(ref em, 0x85); eb(ref em, 0xd2);
    pjcc(ref em, ref patches, 0x8e, bad_size);
    eb(ref em, 0x48); eb(ref em, 0xf7); eb(ref em, 0xc2); e32(ref em, 4095);
    pjcc(ref em, ref patches, 0x85, bad_size);
    eb(ref em, 0x48); eb(ref em, 0x81); eb(ref em, 0xfa); e32(ref em, 524288);
    pjcc(ref em, ref patches, 0x87, bad_size);
    eb(ref em, 0x48); eb(ref em, 0x01); eb(ref em, 0xca);
    pjcc(ref em, ref patches, 0x82, bad_link);
    eb(ref em, 0x49); eb(ref em, 0x3b); eb(ref em, 0x10);
    pjcc(ref em, ref patches, 0x87, bad_link);
    eb(ref em, 0x48); eb(ref em, 0xff); eb(ref em, 0xc0);
    eb(ref em, 0x48); eb(ref em, 0x8b); eb(ref em, 0x09);
    pjmp(ref em, ref patches, walk);
    bindl(ref em, ref labels, locked);
    lower_movi(ref em, REG_ACC, 0 - 1, 1);
    pjmp(ref em, ref patches, finished);
    bindl(ref em, ref labels, bad_link);
    lower_movi(ref em, REG_ACC, 0 - 2, 1);
    pjmp(ref em, ref patches, finished);
    bindl(ref em, ref labels, bad_size);
    lower_movi(ref em, REG_ACC, 0 - 3, 1);
    pjmp(ref em, ref patches, finished);
    bindl(ref em, ref labels, cycle);
    lower_movi(ref em, REG_ACC, 0 - 4, 1);
    bindl(ref em, ref labels, finished);
    return;
  }
SD
awk -v hook="$TMP/hook.sd" '
  /^fn emit_call\(/ { active=1; headers++ }
  { print }
  active && /^[[:space:]]*let kids = node\.kids;[[:space:]]*$/ {
    hits++
    while ((getline line < hook) > 0) print line
    close(hook)
  }
  /^}/ { active=0 }
  END {
    if (headers != 1 || hits != 1) {
      print "task-allocator: emit_call injection must match exactly once" > "/dev/stderr"
      exit 1
    }
  }
' "$TMP/base/cg_expr.sd" > "$TMP/instrumented.sd"
mv "$TMP/instrumented.sd" "$TMP/base/cg_expr.sd"

cat > "$TMP/allocator.sd" <<'SD'
fn allocator_probe(n: int) -> int { return -999; }
fn free_segments() -> int { return -999; }
fn worker() -> int {
  let mask = 0;
  let i = 0;
  while i < 6 {
    mask = mask | allocator_probe(50000);
    i = i + 1;
  }
  return mask;
}
fn single() -> int {
  let t = spawn worker();
  return join(t);
}
fn batch() -> int {
  let a = spawn worker();
  let b = spawn worker();
  let c = spawn worker();
  let d = spawn worker();
  let ma = join(a);
  let mb = join(b);
  let mc = join(c);
  let md = join(d);
  return ma | mb | mc | md;
}
fn main() {
  let mask = single();
  if mask != 0 { print("allocator-mask"); print(mask); return; }
  let count = free_segments();
  if count != 6 { print("free-count"); print(count); return; }
  print("single: mask=0 free=6");
  let i = 0;
  while i < 300 {
    mask = single();
    if mask != 0 { print("sequential-mask"); print(mask); return; }
    count = free_segments();
    if count != 6 { print("sequential-free-count"); print(count); return; }
    i = i + 1;
  }
  print("sequential: 300 passed");
  i = 0;
  while i < 300 {
    mask = batch();
    if mask != 0 { print("concurrent-mask"); print(mask); return; }
    count = free_segments();
    if count < 6 || count > 24 { print("concurrent-free-count"); print(count); return; }
    i = i + 1;
  }
  print("concurrent: 300 x 4 passed");
}
SD
cat > "$TMP/zero.sd" <<'SD'
fn free_segments() -> int { return -999; }
fn zero_worker() -> int {
  let b = buffer(50000);
  let mask = 0;
  if u8(b[0]) != 0 { mask = mask | 1; }
  if u8(b[49999]) != 0 { mask = mask | 2; }
  b[0] = 17;
  b[49999] = 93;
  return mask;
}
fn main() {
  print(free_segments());
  let a = spawn zero_worker();
  print(join(a));
  print(free_segments());
  let b = spawn zero_worker();
  print(join(b));
  print(free_segments());
}
SD
cat > "$TMP/main_growth.sd" <<'SD'
fn allocator_probe(n: int) -> int { return -999; }
fn main() {
  print(allocator_probe(70000000));
}
SD
cat > "$TMP/cap.sd" <<'SD'
fn allocator_probe(n: int) -> int { return -999; }
fn worker() -> int {
  let a = allocator_probe(5000000);
  return a | allocator_probe(4000000);
}
fn main() {
  let t = spawn worker();
  print(join(t));
}
SD
printf '0\n' > "$TMP/main_growth.expected"
printf 'single: mask=0 free=6\nsequential: 300 passed\nconcurrent: 300 x 4 passed\n' > "$TMP/allocator.expected"
printf '0\n0\n1\n0\n1\n' > "$TMP/zero.expected"
printf 'free-count\n1\n' > "$TMP/first.expected"
printf 'allocator-mask\n8\n' > "$TMP/r9.expected"

build() {
  local variant=$1
  timeout -k 5 600 "$TMP/native" "$TMP/$variant/seedc.sd" "$TMP/$variant/compiler" \
    > "$TMP/$variant/build.out" 2> "$TMP/$variant/build.err" \
    || fail "$variant compiler BUILD failed (see $TMP/$variant/build.err)"
  [ ! -s "$TMP/$variant/build.err" ] || fail "$variant compiler BUILD emitted stderr"
  chmod +x "$TMP/$variant/compiler"
}
compile() {
  local variant=$1 fixture=$2
  timeout -k 5 120 "$TMP/$variant/compiler" "$TMP/$fixture.sd" "$TMP/$variant/$fixture.elf" \
    > "$TMP/$variant/$fixture.compile.out" 2> "$TMP/$variant/$fixture.compile.err" \
    || fail "$variant $fixture COMPILE failed (see $TMP/$variant/$fixture.compile.err)"
  [ ! -s "$TMP/$variant/$fixture.compile.err" ] || fail "$variant $fixture COMPILE emitted stderr"
  chmod +x "$TMP/$variant/$fixture.elf"
}
run_case() {
  local variant=$1 fixture=$2 expected=$3 rc=0
  timeout -k 5 45 "$TMP/$variant/$fixture.elf" \
    > "$TMP/$variant/$fixture.out" 2> "$TMP/$variant/$fixture.err" || rc=$?
  [ "$rc" -eq 0 ] || fail "$variant $fixture RUNTIME exit $rc (not an accepted mutant rejection)"
  [ ! -s "$TMP/$variant/$fixture.err" ] || fail "$variant $fixture RUNTIME emitted stderr"
  if ! cmp -s "$TMP/$expected.expected" "$TMP/$variant/$fixture.out"; then
    diff -u "$TMP/$expected.expected" "$TMP/$variant/$fixture.out" >&2 || true
    fail "$variant $fixture RUNTIME diagnosis/stdout mismatch"
  fi
}

build base
compile base allocator
run_case base allocator allocator
compile base zero
run_case base zero zero
compile base main_growth
run_case base main_growth main_growth
compile base cap
rc=0
timeout -k 5 45 "$TMP/base/cap.elf" > "$TMP/base/cap.out" 2> "$TMP/base/cap.err" || rc=$?
printf 'seedc: out of memory or invalid size\n' > "$TMP/cap.expected"
[ "$rc" -eq 1 ] && [ ! -s "$TMP/base/cap.out" ] && cmp -s "$TMP/cap.expected" "$TMP/base/cap.err" \
  || fail "aggregate task ceiling: exit=$rc, expected exact memory diagnostic and no stdout"
printf '%s\n' 'task-allocator: allocator registers, six-segment recycling, 300 sequential and 300 four-worker batches passed' \
  'task-allocator: fresh and recycled local buffer bytes are zero' \
  'task-allocator: main mmap growth preserves registers; aggregate task ceiling rejects 5000000+4000000'

mkdir -p "$TMP/first" "$TMP/r9"
cp "$TMP/base/"*.sd "$TMP/first/"
cp "$TMP/base/"*.sd "$TMP/r9/"
awk '
  /^pub fn emit_task_stub\(/ { active=1; headers++ }
  active && /e32\(ref em, 72\);/ &&
      previous ~ /eb\(ref em, 0x4c\); eb\(ref em, 0x8b\); eb\(ref em, 0xac\); eb\(ref em, 0x24\);/ {
    hits += gsub(/e32\(ref em, 72\);/, "e32(ref em, 80);")
  }
  { print; previous=$0 }
  /^}/ { active=0 }
  END {
    if (headers != 1 || hits != 1) {
      print "task-allocator: current-to-first mutation must match exactly once" > "/dev/stderr"
      exit 1
    }
  }
' "$TMP/base/cg_io_tasks.sd" > "$TMP/first/cg_io_tasks.sd"
awk '
  /^pub fn emit_rt_alloc\(/ { active=1; headers++ }
  active && /pjcc\(ref em, ref patches, 0x85, gok\);/ { growth=1; starts++ }
  active && /bindl\(ref em, ref labels, gok\);/ { growth=0; stops++ }
  growth && /eb\(ref em, 0x41\); eb\(ref em, 0x59\);/ {
    hits += gsub(/eb\(ref em, 0x41\); eb\(ref em, 0x59\);/,
        "eb(ref em, 0x48); eb(ref em, 0x83); eb(ref em, 0xc4); eb(ref em, 8);")
  }
  { print }
  /^}/ { active=0; growth=0 }
  END {
    if (headers != 1 || starts != 1 || stops != 1 || hits != 1) {
      print "task-allocator: task-growth pop-r9 mutation must match exactly once" > "/dev/stderr"
      exit 1
    }
  }
' "$TMP/base/runtime.sd" > "$TMP/r9/runtime.sd"
! cmp -s "$TMP/base/cg_io_tasks.sd" "$TMP/first/cg_io_tasks.sd" || fail 'current-to-first mutation was not applied'
! cmp -s "$TMP/base/runtime.sd" "$TMP/r9/runtime.sd" || fail 'task-growth pop-r9 mutation was not applied'
for variant in first r9; do
  build "$variant"
  compile "$variant" allocator
  run_case "$variant" allocator "$variant"
  printf 'task-allocator: rejected applied %s mutant with exact runtime diagnosis\n' "$variant"
done
printf '%s\n' 'task-allocator: PASS (r9 mask=8; wrong return head free-count=1)'
