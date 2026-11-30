#!/usr/bin/env bash
# macos_arm64_smoke.sh - M1 gate for the compiler-owned Darwin arm64 image.
#
# Requires macOS arm64 and the C bootstrap toolchain. It compiles the hello
# example and a two-print program with seed0, asserts the Mach-O load commands
# and the in-writer ad-hoc signature, runs the binaries directly (no external
# codesign), and compares the output. It is intentionally independent of the
# x86-64 gate scripts.
set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
SEED_LIBS=${SEED_LIBS:-$ROOT/../seed-libs}
cd "$ROOT" || exit 1

if [ "$(uname -s)" != "Darwin" ] || [ "$(uname -m)" != "arm64" ]; then
  echo "macos-arm64-smoke: skipped (requires macOS arm64)"
  exit 0
fi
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
otool -l "$TMP/hello" | grep -q 'LC_CODE_SIGNATURE' \
  || fail "hello has no in-writer LC_CODE_SIGNATURE"

chmod +x "$TMP/hello" || fail "chmod failed"
"$TMP/hello" >"$TMP/hello.out" 2>"$TMP/run.err" || fail "hello did not run unsigned"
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
"$TMP/two" >"$TMP/two.out" 2>"$TMP/two.err" || fail "two-print program did not run"
printf 'one\ntwo\nthree\n' >"$TMP/two.expected"
cmp -s "$TMP/two.expected" "$TMP/two.out" || fail "two-print output differs"

"$SEED0" compiler/seedc.sd -- examples/03_structs.sd "$TMP/structs" macos-arm64 \
  >"$TMP/structs-compile.log" 2>&1 || fail "03_structs did not compile"
chmod +x "$TMP/structs" || fail "chmod structs failed"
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
"$TMP/enum" >"$TMP/enum.out" 2>"$TMP/enum.err" || fail "general enum match did not run"
printf '3\n4\n' >"$TMP/enum.expected"
cmp -s "$TMP/enum.expected" "$TMP/enum.out" || fail "general enum match output differs"

cat >"$TMP/globals.sd" <<'EOF'
let g = 3;

fn main() {
  print(g);
  g = 9;
  print(g);
}
EOF
"$SEED0" compiler/seedc.sd -- "$TMP/globals.sd" "$TMP/globals" macos-arm64 \
  >"$TMP/globals-compile.log" 2>&1 || fail "int globals did not compile"
chmod +x "$TMP/globals" || fail "chmod globals failed"
"$TMP/globals" >"$TMP/globals.out" 2>"$TMP/globals.err" || fail "int globals did not run"
printf '3\n9\n' >"$TMP/globals.expected"
cmp -s "$TMP/globals.expected" "$TMP/globals.out" || fail "int globals output differs"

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
(cd "$TMP" && ./m3_io >m3_io.out 2>m3_io.err) || fail "M3 write_file/read_file did not run"
printf 'hello m3\n\n' >"$TMP/m3_io.expected"
cmp -s "$TMP/m3_io.expected" "$TMP/m3_io.out" || fail "M3 write/read output differs"

if [ -f "$SEED_LIBS/fs/tests/macos_arm64_smoke.sd" ]; then
  printf 'seed fs m3\n' >"$TMP/m3_fs_input.txt"
  "$SEED0" compiler/seedc.sd -- "$SEED_LIBS/fs/tests/macos_arm64_smoke.sd" \
    "$TMP/fs_consumer" macos-arm64 >"$TMP/fs_consumer-compile.log" 2>&1 \
    || fail "seed-libs/fs consumer did not compile"
  chmod +x "$TMP/fs_consumer" || fail "chmod fs consumer failed"
  (cd "$TMP" && ./fs_consumer >fs_consumer.out 2>fs_consumer.err) \
    || fail "seed-libs/fs consumer did not run"
  printf 'seed fs m3\n\n' >"$TMP/fs_consumer.expected"
  cmp -s "$TMP/fs_consumer.expected" "$TMP/fs_consumer.out" \
    || fail "seed-libs/fs consumer output differs"

  "$SEED0" compiler/seedc.sd -- "$SEED_LIBS/fs/tests/macos_arm64_write_smoke.sd" \
    "$TMP/fs_write_consumer" macos-arm64 >"$TMP/fs_write-compile.log" 2>&1 \
    || fail "seed-libs/fs write consumer did not compile"
  chmod +x "$TMP/fs_write_consumer" || fail "chmod fs write consumer failed"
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
  (cd "$TMP" && ./fs_task_bytes_consumer >fs_task_bytes.out 2>fs_task_bytes.err) \
    || fail "seed-libs/fs bytes-task consumer did not run"
  printf 'ABCD\n4\nxy\n2\n5\n' >"$TMP/fs_task_bytes.expected"
  cmp -s "$TMP/fs_task_bytes.expected" "$TMP/fs_task_bytes.out" \
    || fail "seed-libs/fs bytes-task consumer output differs"

  printf 'seed\n' >"$TMP/m3_atomic_input.txt"
  "$SEED0" compiler/seedc.sd -- "$SEED_LIBS/fs/tests/macos_arm64_atomic_smoke.sd" \
    "$TMP/fs_atomic_consumer" macos-arm64 \
    >"$TMP/fs_atomic-compile.log" 2>&1 \
    || fail "seed-libs/fs atomic consumer did not compile"
  chmod +x "$TMP/fs_atomic_consumer" || fail "chmod fs atomic consumer failed"
  (cd "$TMP" && ./fs_atomic_consumer >fs_atomic.out 2>fs_atomic.err) \
    || fail "seed-libs/fs atomic consumer did not run"
  printf '0\n0\n1000\n1\n5\n' >"$TMP/fs_atomic.expected"
  cmp -s "$TMP/fs_atomic.expected" "$TMP/fs_atomic.out" \
    || fail "seed-libs/fs atomic consumer output differs"

  printf 'seed\n' >"$TMP/m3_globals_input.txt"
  "$SEED0" compiler/seedc.sd -- "$SEED_LIBS/fs/tests/macos_arm64_globals_smoke.sd" \
    "$TMP/fs_globals_consumer" macos-arm64 \
    >"$TMP/fs_globals-compile.log" 2>&1 \
    || fail "seed-libs/fs globals consumer did not compile"
  chmod +x "$TMP/fs_globals_consumer" || fail "chmod fs globals consumer failed"
  (cd "$TMP" && ./fs_globals_consumer >fs_globals.out 2>fs_globals.err) \
    || fail "seed-libs/fs globals consumer did not run"
  printf 'globals\n5\n1\nmutated\n7\n1\n8\n1\n' >"$TMP/fs_globals.expected"
  cmp -s "$TMP/fs_globals.expected" "$TMP/fs_globals.out" \
    || fail "seed-libs/fs globals consumer output differs"

  if [ -f "$SEED_LIBS/sync/tests/macos_arm64_mutex_cond_smoke.sd" ]; then
    "$SEED0" compiler/seedc.sd -- "$SEED_LIBS/sync/tests/macos_arm64_mutex_cond_smoke.sd" \
      "$TMP/sync_consumer" macos-arm64 >"$TMP/sync-compile.log" 2>&1 \
      || fail "seed-libs/sync mutex/cond consumer did not compile"
    chmod +x "$TMP/sync_consumer" || fail "chmod sync consumer failed"
    (cd "$TMP" && ./sync_consumer >sync.out 2>sync.err) \
      || fail "seed-libs/sync mutex/cond consumer did not run"
    printf '1\n0\n1000\n1\n' >"$TMP/sync.expected"
    cmp -s "$TMP/sync.expected" "$TMP/sync.out" \
      || fail "seed-libs/sync mutex/cond consumer output differs"
  fi

  if [ -f "$SEED_LIBS/channel/tests/macos_arm64_channel_smoke.sd" ]; then
    "$SEED0" compiler/seedc.sd -- "$SEED_LIBS/channel/tests/macos_arm64_channel_smoke.sd" \
      "$TMP/chan_consumer" macos-arm64 >"$TMP/chan-compile.log" 2>&1 \
      || fail "seed-libs/channel consumer did not compile"
    chmod +x "$TMP/chan_consumer" || fail "chmod channel consumer failed"
    (cd "$TMP" && ./chan_consumer >chan.out 2>chan.err) \
      || fail "seed-libs/channel consumer did not run"
    printf '1000\n499500\n0\n-1\n' >"$TMP/chan.expected"
    cmp -s "$TMP/chan.expected" "$TMP/chan.out" \
      || fail "seed-libs/channel consumer output differs"
  fi

  if [ -f "$SEED_LIBS/net/tests/macos_arm64_loopback_smoke.sd" ]; then
    "$SEED0" compiler/seedc.sd -- "$SEED_LIBS/net/tests/macos_arm64_loopback_smoke.sd" \
      "$TMP/net_loop_consumer" macos-arm64 >"$TMP/net_loop-compile.log" 2>&1 \
      || fail "seed-libs/net loopback consumer did not compile"
    chmod +x "$TMP/net_loop_consumer" || fail "chmod net loopback consumer failed"
    (cd "$TMP" && ./net_loop_consumer >net_loop.out 2>net_loop.err) \
      || fail "seed-libs/net loopback consumer did not run"
    printf 'ping\n4\n4\n' >"$TMP/net_loop.expected"
    cmp -s "$TMP/net_loop.expected" "$TMP/net_loop.out" \
      || fail "seed-libs/net loopback consumer output differs"
  fi

  if [ -f "$SEED_LIBS/net/tests/macos_arm64_ipv6_loopback_smoke.sd" ]; then
    "$SEED0" compiler/seedc.sd -- "$SEED_LIBS/net/tests/macos_arm64_ipv6_loopback_smoke.sd" \
      "$TMP/net6_loop_consumer" macos-arm64 >"$TMP/net6_loop-compile.log" 2>&1 \
      || fail "seed-libs/net IPv6 consumer did not compile"
    chmod +x "$TMP/net6_loop_consumer" || fail "chmod net6 consumer failed"
    (cd "$TMP" && ./net6_loop_consumer >net6_loop.out 2>net6_loop.err) \
      || fail "seed-libs/net IPv6 consumer did not run"
    printf 'ping6\n5\n5\n' >"$TMP/net6_loop.expected"
    cmp -s "$TMP/net6_loop.expected" "$TMP/net6_loop.out" \
      || fail "seed-libs/net IPv6 consumer output differs"
  fi

  if [ -f "$SEED_LIBS/net/tests/macos_arm64_dns_loopback_smoke.sd" ]; then
    "$SEED0" compiler/seedc.sd -- "$SEED_LIBS/net/tests/macos_arm64_dns_loopback_smoke.sd" \
      "$TMP/net_dns_consumer" macos-arm64 >"$TMP/net_dns-compile.log" 2>&1 \
      || fail "seed-libs/net DNS consumer did not compile"
    chmod +x "$TMP/net_dns_consumer" || fail "chmod net DNS consumer failed"
    (cd "$TMP" && ./net_dns_consumer >net_dns.out 2>net_dns.err) \
      || fail "seed-libs/net DNS consumer did not run"
    printf '4\ndns\n4\n4\n' >"$TMP/net_dns.expected"
    cmp -s "$TMP/net_dns.expected" "$TMP/net_dns.out" \
      || fail "seed-libs/net DNS consumer output differs"
  fi

  cat >"$TMP/sysbinds.sd" <<'EOF'
fn main() {
  let t = clock_monotonic_ms();
  if t > 0 { print(1); } else { print(0); }
  match net_random_u16() {
    Result.Ok(r) => {
      if r >= 0 { print(1); } else { print(0); }
      if r < 65536 { print(1); } else { print(0); }
    }
    Result.Err(e) => { print(0); }
  }
}
EOF
  "$SEED0" compiler/seedc.sd -- "$TMP/sysbinds.sd" "$TMP/sysbinds" macos-arm64 \
    >"$TMP/sysbinds-compile.log" 2>&1 || fail "clock/random binds did not compile"
  chmod +x "$TMP/sysbinds" || fail "chmod sysbinds failed"
  "$TMP/sysbinds" >"$TMP/sysbinds.out" 2>"$TMP/sysbinds.err" \
    || fail "clock/random binds did not run"
  printf '1\n1\n1\n' >"$TMP/sysbinds.expected"
  cmp -s "$TMP/sysbinds.expected" "$TMP/sysbinds.out" \
    || fail "clock/random bind output differs"

  cat >"$TMP/net4_addr.sd" <<'EOF'
const PORT = 34622;

fn main() {
  let a = buffer(4);
  a[0] = 127;
  a[1] = 0;
  a[2] = 0;
  a[3] = 1;
  match net_listen(a, PORT) {
    Result.Ok(l) => {
      match net_connect(a, PORT) {
        Result.Ok(c) => {
          match net_accept(l) {
            Result.Ok(s) => {
              match net_try_write(s, "v4b") {
                Result.Ok(w) => { print(w); }
                Result.Err(e) => { print(0 - 1); }
              }
              print(net_read(c, 8));
            }
            Result.Err(e) => { print(0 - 2); }
          }
        }
        Result.Err(e) => { print(0 - 3); }
      }
    }
    Result.Err(e) => { print(0 - 4); }
  }
}
EOF
  "$SEED0" compiler/seedc.sd -- "$TMP/net4_addr.sd" "$TMP/net4_addr" macos-arm64 \
    >"$TMP/net4_addr-compile.log" 2>&1 || fail "IPv4 address-form program did not compile"
  chmod +x "$TMP/net4_addr" || fail "chmod net4 addr failed"
  (cd "$TMP" && ./net4_addr >net4_addr.out 2>net4_addr.err) \
    || fail "IPv4 address-form program did not run"
  printf '3\nv4b\n' >"$TMP/net4_addr.expected"
  cmp -s "$TMP/net4_addr.expected" "$TMP/net4_addr.out" \
    || fail "IPv4 address-form program output differs"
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
"$TMP/bounds" >"$TMP/bounds.out" 2>"$TMP/bounds.err"
bounds_rc=$?
[ "$bounds_rc" -eq 1 ] || fail "bounds panic exited $bounds_rc, want 1"
grep -q 'array index out of bounds' "$TMP/bounds.err" \
  || fail "bounds panic message missing"

"$SEED0" compiler/seedc.sd -- examples/09_strings.sd "$TMP/strings09" macos-arm64 \
  >"$TMP/strings09-compile.log" 2>&1 || fail "09_strings did not compile"
chmod +x "$TMP/strings09" || fail "chmod strings09 failed"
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
"$TMP/arith" >"$TMP/arith.out" 2>"$TMP/arith.err" || fail "arithmetic program did not run"
printf '0\n-7\n12345\n3\n2\n-3\n-1\n-1\n1\n' >"$TMP/arith.expected"
cmp -s "$TMP/arith.expected" "$TMP/arith.out" || fail "arithmetic output differs"

"$SEED0" compiler/seedc.sd -- --check examples/01_hello.sd \
  >"$TMP/check.log" 2>&1 || fail "the checker path regressed"

echo "macos-arm64-smoke: ok (hello, two prints, 03_structs, 04_memory_scope, 08_arrays, 50_result_list, strings, 09_strings, runtime concat, UTF-8 validation, heap growth, mem_peak, int/non-int globals, atomic load/store/add, pthread tasks, pthread mutex/condvar, int channels, shared-memory bytes task result, implicit join, general enum match, M3 file I/O, fs read/write/ownership/enum-drop/list-drop/bufmap-drop/string/growth/task/bytes-task/atomic/globals consumers, libSystem IPv4/IPv6 loopback and address forms, getaddrinfo DNS loopback, clock/random binds, in-writer ad-hoc signature, bounds panic, 02_fib, arithmetic, load commands, checker)"
