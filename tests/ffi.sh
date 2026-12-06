#!/usr/bin/env bash
# Exercises the Linux x86-64 extern ABI and verifies static output stays default.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
fail() { echo "ffi: FAIL $*" >&2; exit 1; }

if [ -n "${SEEDC:-}" ] && [ -x "$SEEDC" ]; then
  cp "$SEEDC" "$TMP/seedc"
  chmod +x "$TMP/seedc"
else
  [ -x "$ROOT/bootstrap/seed0" ] \
    || make -C "$ROOT/bootstrap" seed0 >/dev/null 2>&1 \
    || { echo "ffi: the stage-0 (seed0) build failed" >&2; exit 1; }
  "$ROOT/bootstrap/seed0" "$ROOT/tools/seed/seed_compile.sd" -- \
    "$ROOT/compiler/seedc.sd" -o "$TMP/seedc" \
    --cache "${SEED_BUILD_CACHE:-$TMP/cache}" >/dev/null
fi

cat >"$TMP/native.c" <<'EOF'
#include <stdint.h>
#include <fcntl.h>
#include <pthread.h>
#include <unistd.h>
#include <stdbool.h>
int64_t seed_add(int64_t a, int64_t b) { return a + b; }
_Bool seed_even(int64_t n) { return (n & 1) == 0; }
_Bool seed_bytes_ptr(const uint8_t *p) { return p != 0 && p[0] == 42; }
_Bool seed_file_fd(int64_t fd) { return fcntl((int)fd, F_GETFD) >= 0; }
static _Thread_local int64_t seed_tls_value;
static pthread_barrier_t seed_tls_barrier;
static pthread_once_t seed_tls_once = PTHREAD_ONCE_INIT;
static void seed_tls_init(void) { pthread_barrier_init(&seed_tls_barrier, 0, 2); }
_Bool seed_tls_isolated(int64_t value) {
  pthread_once(&seed_tls_once, seed_tls_init);
  seed_tls_value = value;
  pthread_barrier_wait(&seed_tls_barrier);
  return seed_tls_value == value;
}
EOF
cc -shared -fPIC -pthread -Wl,-soname,libseedffi.so.1 \
  -o "$TMP/libseedffi.so.1" "$TMP/native.c"

cat >"$TMP/ffi.sd" <<'EOF'
extern fn seed_add(a: int, b: int) -> int from "libseedffi.so.1";
extern fn seed_even(n: int) -> bool from "libseedffi.so.1";
extern fn seed_bytes_ptr(p: ptr u8) -> bool from "libseedffi.so.1";
extern fn seed_file_fd(fd: int) -> bool from "libseedffi.so.1";
fn main() {
  let data = buffer(4);
  data[0] = 42;
  let output = open("/dev/null", "w");
  let raw = buffer(4);
  raw[0] = 128;
  raw[1] = 0;
  raw[2] = 255;
  raw[3] = 99;
  let copied = string_from_bytes(raw, 3);
  if len(copied) != 3 || byte_at(copied, 0) != 128 ||
     byte_at(copied, 1) != 0 || byte_at(copied, 2) != 255 {
    die("string_from_bytes must preserve arbitrary bytes");
  }
  unsafe {
    if seed_add(20, 22) != 42 { die("extern int result"); }
    if !seed_even(42) { die("extern bool result"); }
    if !seed_bytes_ptr(bytes_ptr(data)) { die("bytes_ptr result"); }
    if !seed_file_fd(file_fd(output)) { die("file_fd result"); }
  }
  close(output);
  print(42);
}
EOF
"$TMP/seedc" "$TMP/ffi.sd" "$TMP/ffi" >/dev/null
chmod +x "$TMP/ffi"
readelf -l "$TMP/ffi" 2>/dev/null | grep -q 'Requesting program interpreter' || \
  fail "extern executable has no PT_INTERP"
readelf -d "$TMP/ffi" 2>/dev/null | grep -q 'libseedffi.so.1' || \
  fail "extern executable has no DT_NEEDED"
output="$(LD_LIBRARY_PATH="$TMP${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" "$TMP/ffi")"
[ "$output" = 42 ] || fail "unexpected extern output: $output"

cat >"$TMP/static.sd" <<'EOF'
fn main() { print(7); }
EOF
"$TMP/seedc" "$TMP/static.sd" "$TMP/static" >/dev/null
chmod +x "$TMP/static"
if readelf -l "$TMP/static" 2>/dev/null | grep -q 'Requesting program interpreter'; then
  fail "program without extern declarations is not static"
fi
output="$("$TMP/static")"
[ "$output" = 7 ] || fail "unexpected static output: $output"

cat >"$TMP/unsafe.sd" <<'EOF'
extern fn seed_add(a: int, b: int) -> int from "libseedffi.so.1";
fn main() { print(seed_add(1, 2)); }
EOF
if "$TMP/seedc" "$TMP/unsafe.sd" "$TMP/unsafe" >"$TMP/out" 2>&1; then
  fail "safe context accepted an extern call"
fi
grep -q "requires an unsafe block" "$TMP/out" || \
  fail "unsafe diagnostic missing"

cat >"$TMP/task-ffi.sd" <<'EOF'
extern fn seed_add(a: int, b: int) -> int from "libseedffi.so.1";
extern fn seed_tls_isolated(value: int) -> bool from "libseedffi.so.1";
fn call_native(value: int) -> int {
  unsafe { if seed_tls_isolated(value) { return 1; } }
  return 0;
}
fn worker(value: int) -> int { return call_native(value); }
fn main() {
  let first = spawn worker(41);
  let second = spawn worker(42);
  if join(first) != 1 || join(second) != 1 {
    die("native thread-local storage was shared across Seed tasks");
  }
  print(1);
}
EOF
"$TMP/seedc" "$TMP/task-ffi.sd" "$TMP/task-ffi" >/dev/null
chmod +x "$TMP/task-ffi"
readelf -d "$TMP/task-ffi" 2>/dev/null | grep -q 'libpthread.so.0' || \
  fail "FFI task executable has no pthread compatibility dependency"
task_output="$(LD_LIBRARY_PATH="$TMP${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" "$TMP/task-ffi")"
[ "$task_output" = 1 ] || fail "native task TLS test failed: $task_output"

echo "ffi: ok"
