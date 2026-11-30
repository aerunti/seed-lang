#!/usr/bin/env bash
# macos_x86_64_smoke.sh - M5 gate for the compiler-owned Darwin x86-64 image.
#
# Requires macOS. On Apple Silicon the binaries run through Rosetta 2; on an
# Intel Mac they run natively. The slice is hello, ints, control, calls,
# structs, fixed arrays, buffers, mem_live, strings, file I/O and TCP loopback
# sockets. Tasks, FFI, read_dir, UDP and args() are refused by the target.
set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT" || exit 1

if [ "$(uname -s)" != "Darwin" ]; then
  echo "macos-x86-64-smoke: skipped (requires macOS)"
  exit 0
fi
if [ "$(uname -m)" = "arm64" ]; then
  if ! arch -x86_64 /usr/bin/true >/dev/null 2>&1; then
    echo "macos-x86-64-smoke: skipped (requires Rosetta 2 on Apple Silicon)"
    exit 0
  fi
fi
for tool in file otool codesign; do
  command -v "$tool" >/dev/null 2>&1 || {
    echo "macos-x86-64-smoke: $tool is required" >&2
    exit 1
  }
done

TMP=$(mktemp -d "${TMPDIR:-/tmp}/seed-m5.XXXXXX") || exit 1
trap 'rm -rf "$TMP"' EXIT

if ! make -C bootstrap seed0 >"$TMP/bootstrap.log" 2>&1; then
  echo "macos-x86-64-smoke: bootstrap failed" >&2
  sed 's/^/  /' "$TMP/bootstrap.log" >&2
  exit 1
fi
SEED0="$ROOT/bootstrap/seed0"

fail() {
  echo "macos-x86-64-smoke: FAIL - $1" >&2
  for f in "$TMP/compile.log" "$TMP/run.err" "$TMP/srv.err" "$TMP/cli.err"; do
    [ -f "$f" ] && sed 's/^/  /' "$f" >&2
  done
  exit 1
}

# compile_signed SOURCE OUT: compile for macos-x86-64 and verify the container.
compile_signed() {
  "$SEED0" compiler/seedc.sd -- "$1" "$2" macos-x86-64 \
    >"$TMP/compile.log" 2>&1 || fail "$(basename "$1") did not compile"
  file "$2" | grep -q 'Mach-O 64-bit executable x86_64' \
    || fail "$(basename "$1") is not an x86-64 Mach-O"
  otool -l "$2" | grep -q 'LC_MAIN' \
    || fail "$(basename "$1") has no LC_MAIN"
  otool -l "$2" | grep -q '/usr/lib/libSystem.B.dylib' \
    || fail "$(basename "$1") does not load libSystem"
  otool -l "$2" | grep -q 'LC_CODE_SIGNATURE' \
    || fail "$(basename "$1") has no in-writer LC_CODE_SIGNATURE"
  codesign -v "$2" >"$TMP/codesign.log" 2>&1 \
    || fail "$(basename "$1") signature is invalid"
  chmod +x "$2" || fail "chmod $(basename "$1") failed"
}

run_example() {
  name=$1
  compile_signed "examples/$name.sd" "$TMP/$name"
  "$TMP/$name" >"$TMP/run.out" 2>"$TMP/run.err" || fail "$name did not run"
  cmp -s "examples/$name.out" "$TMP/run.out" || {
    echo "macos-x86-64-smoke: expected:" >&2
    sed 's/^/  /' "examples/$name.out" >&2
    echo "macos-x86-64-smoke: got:" >&2
    sed 's/^/  /' "$TMP/run.out" >&2
    fail "$name output differs"
  }
}

run_example 01_hello
run_example 02_fib
run_example 03_structs
run_example 04_memory_scope
run_example 08_arrays
run_example 09_strings

# ---- file I/O: open/write/close through write_file, open/fstat/read/close
# through read_file. Runs in its own directory so the relative path is local.
mkdir -p "$TMP/io" || fail "mkdir failed"
cat >"$TMP/files.sd" <<'EOF'
fn main() {
  write_file("m5_files.txt", "seed x64 files\n");
  let s = read_file("m5_files.txt");
  print(len(s));
  print(s);
}
EOF
compile_signed "$TMP/files.sd" "$TMP/m5_files"
(cd "$TMP/io" && "$TMP/m5_files" >"$TMP/files.out" 2>"$TMP/run.err") \
  || fail "file I/O program did not run"
printf '15\nseed x64 files\n\n' >"$TMP/files.expected"
cmp -s "$TMP/files.expected" "$TMP/files.out" || {
  echo "macos-x86-64-smoke: file expected:" >&2
  sed 's/^/  /' "$TMP/files.expected" >&2
  echo "macos-x86-64-smoke: file got:" >&2
  sed 's/^/  /' "$TMP/files.out" >&2
  fail "file I/O output differs"
}

# ---- TCP loopback: two processes, because tasks are still outside this target.
# The server listens on 127.0.0.1 and blocks in accept; the client connects,
# writes four bytes and reads the reply.
PORT=$((41000 + ($$ % 8000)))
cat >"$TMP/server.sd" <<EOF
fn main() {
  match net_listen($PORT) {
    Result.Ok(l) => {
      match net_accept(l) {
        Result.Ok(c) => {
          print(net_read(c, 16));
          match net_try_write(c, "pong") {
            Result.Ok(w) => { print(w); }
            Result.Err(e) => { print(0 - 1); }
          }
        }
        Result.Err(e) => { print(0 - 2); }
      }
    }
    Result.Err(e) => { print(0 - 3); }
  }
}
EOF
cat >"$TMP/client.sd" <<EOF
fn main() {
  match net_connect($PORT) {
    Result.Ok(f) => {
      match net_try_write(f, "ping") {
        Result.Ok(w) => { print(w); }
        Result.Err(e) => { print(0 - 1); }
      }
      print(net_read(f, 16));
    }
    Result.Err(e) => { print(0 - 2); }
  }
}
EOF
compile_signed "$TMP/server.sd" "$TMP/m5_server"
compile_signed "$TMP/client.sd" "$TMP/m5_client"
"$TMP/m5_server" >"$TMP/srv.out" 2>"$TMP/srv.err" &
spid=$!
sleep 1
"$TMP/m5_client" >"$TMP/cli.out" 2>"$TMP/cli.err" || {
  kill "$spid" 2>/dev/null
  fail "socket client did not run"
}
i=0
while kill -0 "$spid" 2>/dev/null && [ "$i" -lt 100 ]; do
  sleep 0.1
  i=$((i + 1))
done
kill "$spid" 2>/dev/null
wait "$spid" 2>/dev/null
printf 'ping\n4\n' >"$TMP/srv.expected"
printf '4\npong\n' >"$TMP/cli.expected"
cmp -s "$TMP/srv.expected" "$TMP/srv.out" \
  || fail "socket server output differs"
cmp -s "$TMP/cli.expected" "$TMP/cli.out" \
  || fail "socket client output differs"

# ---- universal binary: arm64 slice from the translator + this x86-64 slice.
if [ "$(uname -m)" = "arm64" ] && command -v lipo >/dev/null 2>&1; then
  "$SEED0" compiler/seedc.sd -- examples/01_hello.sd "$TMP/hello_arm64" macos-arm64 \
    >"$TMP/arm-compile.log" 2>&1 || fail "arm64 slice did not compile"
  file "$TMP/hello_arm64" | grep -q 'Mach-O 64-bit executable arm64' \
    || fail "arm64 slice is not an arm64 Mach-O"
  compile_signed examples/01_hello.sd "$TMP/hello_x64"
  lipo -create -output "$TMP/hello_fat" "$TMP/hello_arm64" "$TMP/hello_x64" \
    >"$TMP/lipo.log" 2>&1 || fail "lipo did not create the universal binary"
  lipo -info "$TMP/hello_fat" | grep -q 'x86_64' \
    || fail "universal binary has no x86_64 slice"
  lipo -info "$TMP/hello_fat" | grep -q 'arm64' \
    || fail "universal binary has no arm64 slice"
  codesign --force --sign - "$TMP/hello_fat" >/dev/null 2>&1 \
    || fail "universal binary could not be signed"
  chmod +x "$TMP/hello_fat"
  "$TMP/hello_fat" >"$TMP/fat.out" 2>"$TMP/run.err" \
    || fail "universal binary did not run"
  cmp -s examples/01_hello.out "$TMP/fat.out" \
    || fail "universal binary output differs"
  UNIVERSAL="universal binary"
else
  UNIVERSAL="universal binary skipped (needs arm64 + lipo)"
fi

# The checker path and the target's refusals share the front end with the writer.
"$SEED0" compiler/seedc.sd -- --check examples/01_hello.sd \
  >"$TMP/check.log" 2>&1 || fail "the checker path regressed"

cat >"$TMP/refuse_dir.sd" <<'EOF'
fn main() {
  let r = read_dir("/");
}
EOF
if "$SEED0" compiler/seedc.sd -- "$TMP/refuse_dir.sd" "$TMP/refuse_dir" macos-x86-64 \
   >"$TMP/refuse_dir.log" 2>&1; then
  fail "read_dir() was accepted on macos-x86-64"
fi
grep -q 'not available' "$TMP/refuse_dir.log" \
  || fail "the read_dir refusal message is missing"

cat >"$TMP/refuse_udp.sd" <<'EOF'
fn main() {
  let a = buffer(4);
  let r = net_udp_exchange(a, 9, a, 16);
}
EOF
if "$SEED0" compiler/seedc.sd -- "$TMP/refuse_udp.sd" "$TMP/refuse_udp" macos-x86-64 \
   >"$TMP/refuse_udp.log" 2>&1; then
  fail "net_udp_exchange() was accepted on macos-x86-64"
fi
grep -q 'not available' "$TMP/refuse_udp.log" \
  || fail "the UDP refusal message is missing"

cat >"$TMP/refuse_spawn.sd" <<'EOF'
fn work() -> int { return 1; }
fn main() {
  let t = spawn work();
  print(join(t));
}
EOF
if "$SEED0" compiler/seedc.sd -- "$TMP/refuse_spawn.sd" "$TMP/refuse_spawn" macos-x86-64 \
   >"$TMP/refuse_spawn.log" 2>&1; then
  fail "spawn() was accepted on macos-x86-64"
fi
grep -q 'spawn' "$TMP/refuse_spawn.log" \
  || fail "the task refusal message is missing"

cat >"$TMP/refuse_args.sd" <<'EOF'
fn main() {
  let a = args();
}
EOF
if "$SEED0" compiler/seedc.sd -- "$TMP/refuse_args.sd" "$TMP/refuse_args" macos-x86-64 \
   >"$TMP/refuse_args.log" 2>&1; then
  fail "args() was accepted on macos-x86-64"
fi
grep -q "args" "$TMP/refuse_args.log" \
  || fail "the macOS x86-64 args refusal is missing"

echo "macos-x86-64-smoke: ok (01_hello, 02_fib, 03_structs, 04_memory_scope, 08_arrays, 09_strings, file I/O, TCP loopback, $UNIVERSAL, load commands, in-writer signature, checker, out-of-scope refusals)"
