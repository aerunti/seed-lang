#!/usr/bin/env bash
# macos_arm64_smoke.sh - M1 gate for the compiler-owned Darwin arm64 image.
#
# Requires macOS arm64, the C bootstrap toolchain and codesign. It compiles the
# hello example and a two-print program with seed0, asserts the Mach-O load
# commands, signs ad hoc, runs both, and compares the output. It is intentionally
# independent of the x86-64 gate scripts.
set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
SEED_LIBS=${SEED_LIBS:-$ROOT/../seed-libs}
cd "$ROOT" || exit 1

if [ "$(uname -s)" != "Darwin" ] || [ "$(uname -m)" != "arm64" ]; then
  echo "macos-arm64-smoke: skipped (requires macOS arm64)"
  exit 0
fi
command -v codesign >/dev/null 2>&1 || {
  echo "macos-arm64-smoke: codesign is required" >&2
  exit 1
}
command -v file >/dev/null 2>&1 || {
  echo "macos-arm64-smoke: file is required" >&2
  exit 1
}

TMP=$(mktemp -d "${TMPDIR:-/tmp}/seed-m1.XXXXXX") || exit 1
trap 'rm -rf "$TMP"' EXIT

if ! make -C bootstrap seed0 >"$TMP/bootstrap.log" 2>&1; then
  echo "macos-arm64-smoke: bootstrap failed" >&2
  sed 's/^/  /' "$TMP/bootstrap.log" >&2
  exit 1
fi
SEED0="$ROOT/bootstrap/seed0"

fail() {
  echo "macos-arm64-smoke: FAIL - $1" >&2
  if [ -f "$TMP/compile.log" ]; then sed 's/^/  /' "$TMP/compile.log" >&2; fi
  if [ -f "$TMP/run.err" ]; then sed 's/^/  /' "$TMP/run.err" >&2; fi
  exit 1
}

"$SEED0" compiler/seedc.sd -- examples/01_hello.sd "$TMP/hello" macos-arm64 \
  >"$TMP/compile.log" 2>&1 || fail "hello did not compile"
file "$TMP/hello" | grep -q 'Mach-O 64-bit executable arm64' \
  || fail "hello is not an arm64 Mach-O"
otool -l "$TMP/hello" | grep -q 'LC_LOAD_DYLINKER' \
  || fail "hello has no LC_LOAD_DYLINKER"
otool -l "$TMP/hello" | grep -q '/usr/lib/libSystem.B.dylib' \
  || fail "hello does not load libSystem"
otool -l "$TMP/hello" | grep -q 'LC_MAIN' \
  || fail "hello has no LC_MAIN"

chmod +x "$TMP/hello" || fail "chmod failed"
codesign --force --sign - "$TMP/hello" >"$TMP/sign.log" 2>&1 \
  || fail "codesign failed"
"$TMP/hello" >"$TMP/hello.out" 2>"$TMP/run.err" || fail "hello did not run"
cmp -s examples/01_hello.out "$TMP/hello.out" || {
  echo "macos-arm64-smoke: expected:" >&2
  sed 's/^/  /' examples/01_hello.out >&2
  echo "macos-arm64-smoke: got:" >&2
  sed 's/^/  /' "$TMP/hello.out" >&2
  fail "hello output differs"
}

cat >"$TMP/two.sd" <<'EOF'
fn main() {
  print("one");
  print("two\nthree");
}
EOF
"$SEED0" compiler/seedc.sd -- "$TMP/two.sd" "$TMP/two" macos-arm64 \
  >"$TMP/two-compile.log" 2>&1 || fail "two-print program did not compile"
chmod +x "$TMP/two" || fail "chmod two failed"
codesign --force --sign - "$TMP/two" >"$TMP/two-sign.log" 2>&1 \
  || fail "codesign two failed"
"$TMP/two" >"$TMP/two.out" 2>"$TMP/two.err" || fail "two-print program did not run"
printf 'one\ntwo\nthree\n' >"$TMP/two.expected"
cmp -s "$TMP/two.expected" "$TMP/two.out" || fail "two-print output differs"

"$SEED0" compiler/seedc.sd -- examples/03_structs.sd "$TMP/structs" macos-arm64 \
  >"$TMP/structs-compile.log" 2>&1 || fail "03_structs did not compile"
chmod +x "$TMP/structs" || fail "chmod structs failed"
codesign --force --sign - "$TMP/structs" >"$TMP/structs-sign.log" 2>&1 \
  || fail "codesign structs failed"
"$TMP/structs" >"$TMP/structs.out" 2>"$TMP/structs.err" || fail "03_structs did not run"
cmp -s examples/03_structs.out "$TMP/structs.out" || {
  echo "macos-arm64-smoke: expected:" >&2
  sed 's/^/  /' examples/03_structs.out >&2
  echo "macos-arm64-smoke: got:" >&2
  sed 's/^/  /' "$TMP/structs.out" >&2
  fail "03_structs output differs"
}

"$SEED0" compiler/seedc.sd -- examples/04_memory_scope.sd "$TMP/mem" macos-arm64 \
  >"$TMP/mem-compile.log" 2>&1 || fail "04_memory_scope did not compile"
chmod +x "$TMP/mem" || fail "chmod memory failed"
codesign --force --sign - "$TMP/mem" >"$TMP/mem-sign.log" 2>&1 \
  || fail "codesign memory failed"
"$TMP/mem" >"$TMP/mem.out" 2>"$TMP/mem.err" || fail "04_memory_scope did not run"
cmp -s examples/04_memory_scope.out "$TMP/mem.out" || {
  echo "macos-arm64-smoke: expected:" >&2
  sed 's/^/  /' examples/04_memory_scope.out >&2
  echo "macos-arm64-smoke: got:" >&2
  sed 's/^/  /' "$TMP/mem.out" >&2
  fail "04_memory_scope output differs"
}

"$SEED0" compiler/seedc.sd -- examples/08_arrays.sd "$TMP/arrays" macos-arm64 \
  >"$TMP/arrays-compile.log" 2>&1 || fail "08_arrays did not compile"
chmod +x "$TMP/arrays" || fail "chmod arrays failed"
codesign --force --sign - "$TMP/arrays" >"$TMP/arrays-sign.log" 2>&1 \
  || fail "codesign arrays failed"
"$TMP/arrays" >"$TMP/arrays.out" 2>"$TMP/arrays.err" || fail "08_arrays did not run"
cmp -s examples/08_arrays.out "$TMP/arrays.out" || {
  echo "macos-arm64-smoke: expected:" >&2
  sed 's/^/  /' examples/08_arrays.out >&2
  echo "macos-arm64-smoke: got:" >&2
  sed 's/^/  /' "$TMP/arrays.out" >&2
  fail "08_arrays output differs"
}

"$SEED0" compiler/seedc.sd -- examples/50_result_list.sd "$TMP/result_list" macos-arm64 \
  >"$TMP/result_list-compile.log" 2>&1 || fail "50_result_list did not compile"
chmod +x "$TMP/result_list" || fail "chmod result_list failed"
codesign --force --sign - "$TMP/result_list" >"$TMP/result_list-sign.log" 2>&1 \
  || fail "codesign result_list failed"
"$TMP/result_list" >"$TMP/result_list.out" 2>"$TMP/result_list.err" \
  || fail "50_result_list did not run"
cmp -s examples/50_result_list.out "$TMP/result_list.out" || {
  echo "macos-arm64-smoke: expected:" >&2
  sed 's/^/  /' examples/50_result_list.out >&2
  echo "macos-arm64-smoke: got:" >&2
  sed 's/^/  /' "$TMP/result_list.out" >&2
  fail "50_result_list output differs"
}

cat >"$TMP/strings.sd" <<'EOF'
fn main() {
  let s = "hello";
  print(s);
  print(len(s));
  print(byte_at(s, 0));
}
EOF
"$SEED0" compiler/seedc.sd -- "$TMP/strings.sd" "$TMP/strings" macos-arm64 \
  >"$TMP/strings-compile.log" 2>&1 || fail "string-local program did not compile"
chmod +x "$TMP/strings" || fail "chmod strings failed"
codesign --force --sign - "$TMP/strings" >"$TMP/strings-sign.log" 2>&1 \
  || fail "codesign strings failed"
"$TMP/strings" >"$TMP/strings.out" 2>"$TMP/strings.err" || fail "string-local program did not run"
printf 'hello\n5\n104\n' >"$TMP/strings.expected"
cmp -s "$TMP/strings.expected" "$TMP/strings.out" || fail "string-local output differs"

cat >"$TMP/enum.sd" <<'EOF'
enum Shape {
  Circle(int);
  Rect(int, int);
  Empty;
}

fn main() {
  let s: Shape = Shape.Rect(3, 4);
  match s {
    Shape.Circle(r) => { print(r); }
    Shape.Rect(w, h) => { print(w); print(h); }
    Shape.Empty => { print(0); }
  }
}
EOF
"$SEED0" compiler/seedc.sd -- "$TMP/enum.sd" "$TMP/enum" macos-arm64 \
  >"$TMP/enum-compile.log" 2>&1 || fail "general enum match did not compile"
chmod +x "$TMP/enum" || fail "chmod enum failed"
codesign --force --sign - "$TMP/enum" >"$TMP/enum-sign.log" 2>&1 \
  || fail "codesign enum failed"
"$TMP/enum" >"$TMP/enum.out" 2>"$TMP/enum.err" || fail "general enum match did not run"
printf '3\n4\n' >"$TMP/enum.expected"
cmp -s "$TMP/enum.expected" "$TMP/enum.out" || fail "general enum match output differs"

cat >"$TMP/m3_io.sd" <<'EOF'
fn main() {
  write_file("m3_io.txt", "hello m3\n");
  let t = read_file("m3_io.txt");
  print(t);
}
EOF
"$SEED0" compiler/seedc.sd -- "$TMP/m3_io.sd" "$TMP/m3_io" macos-arm64 \
  >"$TMP/m3_io-compile.log" 2>&1 || fail "M3 write_file/read_file did not compile"
chmod +x "$TMP/m3_io" || fail "chmod M3 io failed"
codesign --force --sign - "$TMP/m3_io" >"$TMP/m3_io-sign.log" 2>&1 \
  || fail "codesign M3 io failed"
(cd "$TMP" && ./m3_io >m3_io.out 2>m3_io.err) || fail "M3 write_file/read_file did not run"
printf 'hello m3\n\n' >"$TMP/m3_io.expected"
cmp -s "$TMP/m3_io.expected" "$TMP/m3_io.out" || fail "M3 write/read output differs"

if [ -f "$SEED_LIBS/fs/tests/macos_arm64_smoke.sd" ]; then
  printf 'seed fs m3\n' >"$TMP/m3_fs_input.txt"
  "$SEED0" compiler/seedc.sd -- "$SEED_LIBS/fs/tests/macos_arm64_smoke.sd" \
    "$TMP/fs_consumer" macos-arm64 >"$TMP/fs_consumer-compile.log" 2>&1 \
    || fail "seed-libs/fs consumer did not compile"
  chmod +x "$TMP/fs_consumer" || fail "chmod fs consumer failed"
  codesign --force --sign - "$TMP/fs_consumer" >"$TMP/fs_consumer-sign.log" 2>&1 \
    || fail "codesign fs consumer failed"
  (cd "$TMP" && ./fs_consumer >fs_consumer.out 2>fs_consumer.err) \
    || fail "seed-libs/fs consumer did not run"
  printf 'seed fs m3\n\n' >"$TMP/fs_consumer.expected"
  cmp -s "$TMP/fs_consumer.expected" "$TMP/fs_consumer.out" \
    || fail "seed-libs/fs consumer output differs"

  "$SEED0" compiler/seedc.sd -- "$SEED_LIBS/fs/tests/macos_arm64_write_smoke.sd" \
    "$TMP/fs_write_consumer" macos-arm64 >"$TMP/fs_write-compile.log" 2>&1 \
    || fail "seed-libs/fs write consumer did not compile"
  chmod +x "$TMP/fs_write_consumer" || fail "chmod fs write consumer failed"
  codesign --force --sign - "$TMP/fs_write_consumer" >"$TMP/fs_write-sign.log" 2>&1 \
    || fail "codesign fs write consumer failed"
  (cd "$TMP" && ./fs_write_consumer >fs_write.out 2>fs_write.err) \
    || fail "seed-libs/fs write consumer did not run"
  printf '9\nhello fs\n\n' >"$TMP/fs_write.expected"
  cmp -s "$TMP/fs_write.expected" "$TMP/fs_write.out" \
    || fail "seed-libs/fs write consumer output differs"
  printf 'hello fs\n' >"$TMP/fs_write.file.expected"
  cmp -s "$TMP/fs_write.file.expected" "$TMP/m3_fs_out.txt" \
    || fail "seed-libs/fs write consumer file differs"

  "$SEED0" compiler/seedc.sd -- "$SEED_LIBS/fs/tests/macos_arm64_ownership_smoke.sd" \
    "$TMP/fs_owner_consumer" macos-arm64 >"$TMP/fs_owner-compile.log" 2>&1 \
    || fail "seed-libs/fs ownership consumer did not compile"
  chmod +x "$TMP/fs_owner_consumer" || fail "chmod fs owner consumer failed"
  codesign --force --sign - "$TMP/fs_owner_consumer" >"$TMP/fs_owner-sign.log" 2>&1 \
    || fail "codesign fs owner consumer failed"
  (cd "$TMP" && ./fs_owner_consumer >fs_owner.out 2>fs_owner.err) \
    || fail "seed-libs/fs ownership consumer did not run"
  printf '7\n500\nx\ndrop ok\n\n' >"$TMP/fs_owner.expected"
  cmp -s "$TMP/fs_owner.expected" "$TMP/fs_owner.out" \
    || fail "seed-libs/fs ownership consumer output differs"
  printf 'x' >"$TMP/fs_owner.loop.expected"
  cmp -s "$TMP/fs_owner.loop.expected" "$TMP/m3_fs_drop_loop.txt" \
    || fail "seed-libs/fs ownership loop file differs"
  printf 'drop ok\n' >"$TMP/fs_owner.drop.expected"
  cmp -s "$TMP/fs_owner.drop.expected" "$TMP/m3_fs_drop.txt" \
    || fail "seed-libs/fs ownership drop file differs"

  "$SEED0" compiler/seedc.sd -- "$SEED_LIBS/fs/tests/macos_arm64_enum_drop_smoke.sd" \
    "$TMP/fs_enum_drop_consumer" macos-arm64 >"$TMP/fs_enum_drop-compile.log" 2>&1 \
    || fail "seed-libs/fs enum-drop consumer did not compile"
  chmod +x "$TMP/fs_enum_drop_consumer" || fail "chmod fs enum-drop consumer failed"
  codesign --force --sign - "$TMP/fs_enum_drop_consumer" \
    >"$TMP/fs_enum_drop-sign.log" 2>&1 \
    || fail "codesign fs enum-drop consumer failed"
  (cd "$TMP" && ./fs_enum_drop_consumer >fs_enum_drop.out 2>fs_enum_drop.err) \
    || fail "seed-libs/fs enum-drop consumer did not run"
  printf '1\n0\n2\n' >"$TMP/fs_enum_drop.expected"
  cmp -s "$TMP/fs_enum_drop.expected" "$TMP/fs_enum_drop.out" \
    || fail "seed-libs/fs enum-drop consumer output differs"
  printf 'ok' >"$TMP/fs_enum_drop.file.expected"
  cmp -s "$TMP/fs_enum_drop.file.expected" "$TMP/m3_enum_probe.txt" \
    || fail "seed-libs/fs enum-drop probe file differs"
  printf 'x' >"$TMP/fs_enum_drop.match.expected"
  cmp -s "$TMP/fs_enum_drop.match.expected" "$TMP/m3_enum_match_close.txt" \
    || fail "seed-libs/fs enum-drop match file differs"

  printf 'seed\n' >"$TMP/m3_list_input.txt"
  "$SEED0" compiler/seedc.sd -- "$SEED_LIBS/fs/tests/macos_arm64_list_drop_smoke.sd" \
    "$TMP/fs_list_drop_consumer" macos-arm64 >"$TMP/fs_list_drop-compile.log" 2>&1 \
    || fail "seed-libs/fs list-drop consumer did not compile"
  chmod +x "$TMP/fs_list_drop_consumer" || fail "chmod fs list-drop consumer failed"
  codesign --force --sign - "$TMP/fs_list_drop_consumer" \
    >"$TMP/fs_list_drop-sign.log" 2>&1 \
    || fail "codesign fs list-drop consumer failed"
  (cd "$TMP" && ./fs_list_drop_consumer >fs_list_drop.out 2>fs_list_drop.err) \
    || fail "seed-libs/fs list-drop consumer did not run"
  printf '5\n1\n7\n0\n124750\n0\nseed\n\n' >"$TMP/fs_list_drop.expected"
  cmp -s "$TMP/fs_list_drop.expected" "$TMP/fs_list_drop.out" \
    || fail "seed-libs/fs list-drop consumer output differs"

  printf 'seed\n' >"$TMP/m3_bufmap_input.txt"
  "$SEED0" compiler/seedc.sd -- "$SEED_LIBS/fs/tests/macos_arm64_bufmap_drop_smoke.sd" \
    "$TMP/fs_bufmap_drop_consumer" macos-arm64 \
    >"$TMP/fs_bufmap_drop-compile.log" 2>&1 \
    || fail "seed-libs/fs bufmap-drop consumer did not compile"
  chmod +x "$TMP/fs_bufmap_drop_consumer" || fail "chmod fs bufmap-drop consumer failed"
  codesign --force --sign - "$TMP/fs_bufmap_drop_consumer" \
    >"$TMP/fs_bufmap_drop-sign.log" 2>&1 \
    || fail "codesign fs bufmap-drop consumer failed"
  (cd "$TMP" && ./fs_bufmap_drop_consumer >fs_bufmap_drop.out 2>fs_bufmap_drop.err) \
    || fail "seed-libs/fs bufmap-drop consumer did not run"
  printf '5\n2\n0\n2\n2\n0\nseed\n\n' >"$TMP/fs_bufmap_drop.expected"
  cmp -s "$TMP/fs_bufmap_drop.expected" "$TMP/fs_bufmap_drop.out" \
    || fail "seed-libs/fs bufmap-drop consumer output differs"

  printf 'seed\n' >"$TMP/m3_string_input.txt"
  "$SEED0" compiler/seedc.sd -- "$SEED_LIBS/fs/tests/macos_arm64_string_smoke.sd" \
    "$TMP/fs_string_consumer" macos-arm64 >"$TMP/fs_string-compile.log" 2>&1 \
    || fail "seed-libs/fs string consumer did not compile"
  chmod +x "$TMP/fs_string_consumer" || fail "chmod fs string consumer failed"
  codesign --force --sign - "$TMP/fs_string_consumer" >"$TMP/fs_string-sign.log" 2>&1 \
    || fail "codesign fs string consumer failed"
  (cd "$TMP" && ./fs_string_consumer >fs_string.out 2>fs_string.err)
  string_rc=$?
  [ "$string_rc" -eq 1 ] || fail "string consumer exited $string_rc, want 1"
  printf 'prefix | seed\n\nprefix | seed\n\n' >"$TMP/fs_string.expected"
  cmp -s "$TMP/fs_string.expected" "$TMP/fs_string.out" \
    || fail "seed-libs/fs string consumer output differs"
  printf 'seedc: invalid UTF-8\n' >"$TMP/fs_string.err.expected"
  cmp -s "$TMP/fs_string.err.expected" "$TMP/fs_string.err" \
    || fail "seed-libs/fs string consumer stderr differs"

  dd if=/dev/zero of="$TMP/m3_growth_input.bin" bs=1000 count=60 2>/dev/null \
    || fail "could not create the growth input"
  "$SEED0" compiler/seedc.sd -- "$SEED_LIBS/fs/tests/macos_arm64_growth_smoke.sd" \
    "$TMP/fs_growth_consumer" macos-arm64 >"$TMP/fs_growth-compile.log" 2>&1 \
    || fail "seed-libs/fs growth consumer did not compile"
  chmod +x "$TMP/fs_growth_consumer" || fail "chmod fs growth consumer failed"
  codesign --force --sign - "$TMP/fs_growth_consumer" >"$TMP/fs_growth-sign.log" 2>&1 \
    || fail "codesign fs growth consumer failed"
  (cd "$TMP" && ./fs_growth_consumer >fs_growth.out 2>fs_growth.err) \
    || fail "seed-libs/fs growth consumer did not run"
  printf '60000\n60000\n60000\n60000\n0\n60000\n' >"$TMP/fs_growth.expected"
  cmp -s "$TMP/fs_growth.expected" "$TMP/fs_growth.out" \
    || fail "seed-libs/fs growth consumer output differs"

  printf 'seed\n' >"$TMP/m3_task_input.txt"
  "$SEED0" compiler/seedc.sd -- "$SEED_LIBS/fs/tests/macos_arm64_task_smoke.sd" \
    "$TMP/fs_task_consumer" macos-arm64 >"$TMP/fs_task-compile.log" 2>&1 \
    || fail "seed-libs/fs task consumer did not compile"
  chmod +x "$TMP/fs_task_consumer" || fail "chmod fs task consumer failed"
  codesign --force --sign - "$TMP/fs_task_consumer" >"$TMP/fs_task-sign.log" 2>&1 \
    || fail "codesign fs task consumer failed"
  (cd "$TMP" && ./fs_task_consumer >fs_task.out 2>fs_task.err) \
    || fail "seed-libs/fs task consumer did not run"
  printf 'main\n45\n4950\n5\nfim\n' >"$TMP/fs_task.expected"
  cmp -s "$TMP/fs_task.expected" "$TMP/fs_task.out" \
    || fail "seed-libs/fs task consumer output differs"

  printf 'seed\n' >"$TMP/m3_task_bytes_input.txt"
  "$SEED0" compiler/seedc.sd -- "$SEED_LIBS/fs/tests/macos_arm64_task_bytes_smoke.sd" \
    "$TMP/fs_task_bytes_consumer" macos-arm64 \
    >"$TMP/fs_task_bytes-compile.log" 2>&1 \
    || fail "seed-libs/fs bytes-task consumer did not compile"
  chmod +x "$TMP/fs_task_bytes_consumer" || fail "chmod fs bytes-task consumer failed"
  codesign --force --sign - "$TMP/fs_task_bytes_consumer" \
    >"$TMP/fs_task_bytes-sign.log" 2>&1 \
    || fail "codesign fs bytes-task consumer failed"
  (cd "$TMP" && ./fs_task_bytes_consumer >fs_task_bytes.out 2>fs_task_bytes.err) \
    || fail "seed-libs/fs bytes-task consumer did not run"
  printf 'ABCD\n4\nxy\n2\n5\n' >"$TMP/fs_task_bytes.expected"
  cmp -s "$TMP/fs_task_bytes.expected" "$TMP/fs_task_bytes.out" \
    || fail "seed-libs/fs bytes-task consumer output differs"
else
  echo "macos-arm64-smoke: seed-libs/fs consumer skipped (set SEED_LIBS)"
fi

cat >"$TMP/bounds.sd" <<'EOF'
fn main() {
  let a: [3]int = [1, 2, 3];
  print(a[3]);
}
EOF
"$SEED0" compiler/seedc.sd -- "$TMP/bounds.sd" "$TMP/bounds" macos-arm64 \
  >"$TMP/bounds-compile.log" 2>&1 || fail "bounds program did not compile"
chmod +x "$TMP/bounds" || fail "chmod bounds failed"
codesign --force --sign - "$TMP/bounds" >"$TMP/bounds-sign.log" 2>&1 \
  || fail "codesign bounds failed"
"$TMP/bounds" >"$TMP/bounds.out" 2>"$TMP/bounds.err"
bounds_rc=$?
[ "$bounds_rc" -eq 1 ] || fail "bounds panic exited $bounds_rc, want 1"
grep -q 'array index out of bounds' "$TMP/bounds.err" \
  || fail "bounds panic message missing"

"$SEED0" compiler/seedc.sd -- examples/09_strings.sd "$TMP/strings09" macos-arm64 \
  >"$TMP/strings09-compile.log" 2>&1 || fail "09_strings did not compile"
chmod +x "$TMP/strings09" || fail "chmod strings09 failed"
codesign --force --sign - "$TMP/strings09" >"$TMP/strings09-sign.log" 2>&1 \
  || fail "codesign strings09 failed"
"$TMP/strings09" >"$TMP/strings09.out" 2>"$TMP/strings09.err" || fail "09_strings did not run"
cmp -s examples/09_strings.out "$TMP/strings09.out" || {
  echo "macos-arm64-smoke: expected:" >&2
  sed 's/^/  /' examples/09_strings.out >&2
  echo "macos-arm64-smoke: got:" >&2
  sed 's/^/  /' "$TMP/strings09.out" >&2
  fail "09_strings output differs"
}

"$SEED0" compiler/seedc.sd -- examples/02_fib.sd "$TMP/fib" macos-arm64 \
  >"$TMP/fib-compile.log" 2>&1 || fail "02_fib did not compile"
chmod +x "$TMP/fib" || fail "chmod fib failed"
codesign --force --sign - "$TMP/fib" >"$TMP/fib-sign.log" 2>&1 \
  || fail "codesign fib failed"
"$TMP/fib" >"$TMP/fib.out" 2>"$TMP/fib.err" || fail "02_fib did not run"
cmp -s examples/02_fib.out "$TMP/fib.out" || {
  echo "macos-arm64-smoke: expected:" >&2
  sed 's/^/  /' examples/02_fib.out >&2
  echo "macos-arm64-smoke: got:" >&2
  sed 's/^/  /' "$TMP/fib.out" >&2
  fail "02_fib output differs"
}

cat >"$TMP/arith.sd" <<'EOF'
fn sign(n: int) -> int {
  if n < 0 {
    return -1;
  } else {
    return 1;
  }
}

fn main() {
  print(0);
  print(-7);
  print(12345);
  print(17 / 5);
  print(17 % 5);
  print(-7 / 2);
  print(-7 % 2);
  print(sign(-3));
  print(sign(3));
}
EOF
"$SEED0" compiler/seedc.sd -- "$TMP/arith.sd" "$TMP/arith" macos-arm64 \
  >"$TMP/arith-compile.log" 2>&1 || fail "arithmetic program did not compile"
chmod +x "$TMP/arith" || fail "chmod arith failed"
codesign --force --sign - "$TMP/arith" >"$TMP/arith-sign.log" 2>&1 \
  || fail "codesign arith failed"
"$TMP/arith" >"$TMP/arith.out" 2>"$TMP/arith.err" || fail "arithmetic program did not run"
printf '0\n-7\n12345\n3\n2\n-3\n-1\n-1\n1\n' >"$TMP/arith.expected"
cmp -s "$TMP/arith.expected" "$TMP/arith.out" || fail "arithmetic output differs"

"$SEED0" compiler/seedc.sd -- --check examples/01_hello.sd \
  >"$TMP/check.log" 2>&1 || fail "the checker path regressed"

echo "macos-arm64-smoke: ok (hello, two prints, 03_structs, 04_memory_scope, 08_arrays, 50_result_list, strings, 09_strings, runtime concat, UTF-8 validation, heap growth, mem_peak, pthread tasks, shared-memory bytes task result, implicit join, general enum match, M3 file I/O, fs read/write/ownership/enum-drop/list-drop/bufmap-drop/string/growth/task/bytes-task consumers, bounds panic, 02_fib, arithmetic, load commands, checker)"
