#!/usr/bin/env bash
# macos_x86_64_smoke.sh - M5 gate for the compiler-owned Darwin x86-64 image.
#
# Requires macOS. On Apple Silicon the binaries run through Rosetta 2; on an
# Intel Mac they run natively. The slice is hello, ints, control, calls,
# structs, fixed arrays, buffers, mem_live, strings, file I/O (including
# contained reads), UDP/TCP sockets, accept_wait_signal, libSystem FFI through
# the dyld bind table, pthread-backed tasks (int and bytes, parallel for),
# read_dir, args(), raw syscall() and arm64+x86-64 universal binaries.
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
# pthread-backed tasks: explicit join, implicit scope join, several handles and
# the task-lexical scope rule. Bytes results are refused below.
run_example 24_parallel_for
run_example 25_spawn
run_example 26_spawn_buffer
run_example 27_join_implicit
run_example 35_task_lexical_scope

# ---- spawn + FFI: a task body calls a libSystem function through the bind
# table while another task does pure int math.
cat >"$TMP/taskffi.sd" <<'EOF'
extern fn abs(x: int) -> int from "libc.so.6";
fn soma(t: int) -> int {
  return t * (t - 1) / 2;
}
fn neg(n: int) -> int {
  unsafe { return abs(0 - n); }
}
fn main() {
  let a = spawn soma(100);
  let b = spawn neg(5);
  print(join(a));
  print(join(b));
}
EOF
compile_signed "$TMP/taskffi.sd" "$TMP/m5_taskffi"
"$TMP/m5_taskffi" >"$TMP/taskffi.out" 2>"$TMP/run.err" \
  || fail "spawn+FFI program did not run"
printf '4950\n5\n' >"$TMP/taskffi.expected"
cmp -s "$TMP/taskffi.expected" "$TMP/taskffi.out" \
  || fail "spawn+FFI output differs"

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

# ---- FFI: the Mach-O bind table fills the extern GOT slot from libSystem.
cat >"$TMP/ffi.sd" <<'EOF'
extern fn abs(x: int) -> int from "libc.so.6";
fn main() {
  unsafe { print(abs(0 - 7)); }
}
EOF
compile_signed "$TMP/ffi.sd" "$TMP/m5_ffi"
otool -l "$TMP/m5_ffi" | grep -q 'LC_DYLD_INFO_ONLY' \
  || fail "the FFI program has no LC_DYLD_INFO_ONLY"
"$TMP/m5_ffi" >"$TMP/ffi.out" 2>"$TMP/run.err" || fail "FFI program did not run"
printf '7\n' >"$TMP/ffi.expected"
cmp -s "$TMP/ffi.expected" "$TMP/ffi.out" || fail "FFI output differs"

# A library outside libSystem would need another LC_LOAD_DYLIB and ordinal.
cat >"$TMP/ffi_refuse.sd" <<'EOF'
extern fn OpenSSL_version_num() -> int from "libcrypto.so.3";
fn main() {
  unsafe { print(OpenSSL_version_num()); }
}
EOF
if "$SEED0" compiler/seedc.sd -- "$TMP/ffi_refuse.sd" "$TMP/ffi_refuse" macos-x86-64 \
   >"$TMP/ffi_refuse.log" 2>&1; then
  fail "extern from libcrypto was accepted on macos-x86-64"
fi
grep -q 'not supported' "$TMP/ffi_refuse.log" \
  || fail "the non-libSystem extern refusal is missing"

# ---- raw syscall(): the Linux number and registers go through the BSD
# trampoline, which translates the service set it knows. open+close of a real
# file works; an unmapped service returns -ENOSYS.
cat >"$TMP/syscall.sd" <<'EOF'
fn main() {
  let b = buffer(64);
  let s = "examples/01_hello.sd";
  let i = 0;
  while i < len(s) {
    b[i] = byte_at(s, i);
    i = i + 1;
  }
  b[i] = 0;
  unsafe {
    let fd = syscall(2, bytes_ptr(b), 0, 0, 0, 0, 0);
    print(fd >= 0);
    print(syscall(3, fd, 0, 0, 0, 0, 0));
    print(syscall(150, 0, 0, 0, 0, 0, 0));
  }
}
EOF
compile_signed "$TMP/syscall.sd" "$TMP/m5_syscall"
"$TMP/m5_syscall" >"$TMP/syscall.out" 2>"$TMP/run.err" \
  || fail "raw syscall program did not run"
printf 'true\n0\n-38\n' >"$TMP/syscall.expected"
cmp -s "$TMP/syscall.expected" "$TMP/syscall.out" \
  || fail "raw syscall output differs"

# ---- read_dir: getdirentries64/dirent relayout plus fstatat64/stat relayout.
# Two regular files with known sizes keep the output identical to Linux.
mkdir -p "$TMP/rd" || fail "mkdir read_dir failed"
printf 'abc' >"$TMP/rd/a.txt"
: >"$TMP/rd/b.txt"
cat >"$TMP/readdir.sd" <<EOF
fn main() {
  match read_dir("$TMP/rd") {
    Result.Ok(s) => { print(s); }
    Result.Err(e) => { print("err"); }
  }
}
EOF
compile_signed "$TMP/readdir.sd" "$TMP/m5_readdir"
"$TMP/m5_readdir" >"$TMP/readdir.out" 2>"$TMP/run.err" \
  || fail "read_dir program did not run"
printf 'b.txt\t0\tf\na.txt\t3\tf\n\n' >"$TMP/readdir.expected"
cmp -s "$TMP/readdir.expected" "$TMP/readdir.out" \
  || fail "read_dir output differs"

# ---- arena growth: a buffer over the 64 MiB static heap must reach mmap.
cat >"$TMP/grow.sd" <<'EOF'
fn main() {
  let b = buffer(100000000);
  b[0] = 65;
  b[99999999] = 66;
  print(len(b));
  print(b[0]);
  print(b[99999999]);
}
EOF
compile_signed "$TMP/grow.sd" "$TMP/m5_grow"
"$TMP/m5_grow" >"$TMP/grow.out" 2>"$TMP/run.err" || fail "arena-growth program did not run"
printf '100000000\n65\n66\n' >"$TMP/grow.expected"
cmp -s "$TMP/grow.expected" "$TMP/grow.out" || fail "arena-growth output differs"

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

# ---- net_accept_wait_signal: the third argument is any readable fd (on Linux
# a signalfd; on Darwin a listener/pipe the caller feeds). The wait must win
# on the listener (accept), the control fd (shutdown) and the signal fd.
SIGP=$((PORT + 20))
cat >"$TMP/sigwait.sd" <<EOF
fn main() {
  match net_listen($SIGP) {
    Result.Ok(l) => {
      match net_listen($((SIGP + 1))) {
        Result.Ok(ctl) => {
          match net_listen($((SIGP + 2))) {
            Result.Ok(sig) => {
              let sfd = 0;
              unsafe { sfd = file_fd(sig); }
              match net_connect($SIGP) {
                Result.Ok(c) => {
                  match net_try_write(c, "hi") {
                    Result.Ok(w) => { }
                    Result.Err(e) => { print(0 - 11); }
                  }
                  match net_accept_wait_signal(l, ctl, sfd) {
                    Result.Ok(conn) => { print(net_read(conn, 16)); close(conn); }
                    Result.Err(e) => { print(0 - 1); }
                  }
                  close(c);
                }
                Result.Err(e) => { print(0 - 2); }
              }
              match net_connect($((SIGP + 1))) {
                Result.Ok(c2) => {
                  match net_accept_wait_signal(l, ctl, sfd) {
                    Result.Ok(x) => { print(0 - 3); close(x); }
                    Result.Err(e) => { print(e); }
                  }
                  match net_accept(ctl) {
                    Result.Ok(drain) => { close(drain); }
                    Result.Err(e) => { print(0 - 12); }
                  }
                  close(c2);
                }
                Result.Err(e) => { print(0 - 4); }
              }
              match net_connect($((SIGP + 2))) {
                Result.Ok(c3) => {
                  match net_accept_wait_signal(l, ctl, sfd) {
                    Result.Ok(x) => { print(0 - 5); close(x); }
                    Result.Err(e) => { print(e); }
                  }
                  close(c3);
                }
                Result.Err(e) => { print(0 - 6); }
              }
              close(sig);
            }
            Result.Err(e) => { print(0 - 7); }
          }
          close(ctl);
        }
        Result.Err(e) => { print(0 - 8); }
      }
      close(l);
    }
    Result.Err(e) => { print(0 - 9); }
  }
}
EOF
compile_signed "$TMP/sigwait.sd" "$TMP/m5_sigwait"
"$TMP/m5_sigwait" >"$TMP/sigwait.out" 2>"$TMP/run.err" \
  || fail "net_accept_wait_signal program did not run"
printf 'hi\n-1\n-1\n' >"$TMP/sigwait.expected"
cmp -s "$TMP/sigwait.expected" "$TMP/sigwait.out" \
  || fail "net_accept_wait_signal output differs"

# ---- universal binaries: arm64 slice from the translator + this x86-64 slice.
# The hello proves the container; the file and socket pairs prove the slices
# carry the file/socket surfaces as well.
make_fat() {
  # make_fat BASE: compile BASE.sd for arm64, compile_signed for x86-64, lipo.
  base=$1
  "$SEED0" compiler/seedc.sd -- "$TMP/$base.sd" "$TMP/${base}_arm" macos-arm64 \
    >"$TMP/arm-compile.log" 2>&1 || fail "$base arm64 slice did not compile"
  file "$TMP/${base}_arm" | grep -q 'Mach-O 64-bit executable arm64' \
    || fail "$base arm64 slice is not an arm64 Mach-O"
  compile_signed "$TMP/$base.sd" "$TMP/${base}_x64"
  lipo -create -output "$TMP/${base}_fat" "$TMP/${base}_arm" "$TMP/${base}_x64" \
    >"$TMP/lipo.log" 2>&1 || fail "lipo did not create $base"
  lipo -info "$TMP/${base}_fat" | grep -q 'x86_64' \
    || fail "$base universal has no x86_64 slice"
  lipo -info "$TMP/${base}_fat" | grep -q 'arm64' \
    || fail "$base universal has no arm64 slice"
  codesign --force --sign - "$TMP/${base}_fat" >/dev/null 2>&1 \
    || fail "$base universal could not be signed"
  chmod +x "$TMP/${base}_fat"
}
if [ "$(uname -m)" = "arm64" ] && command -v lipo >/dev/null 2>&1; then
  cp examples/01_hello.sd "$TMP/hello.sd"
  cp examples/01_hello.out "$TMP/hello.out"
  make_fat hello
  "$TMP/hello_fat" >"$TMP/fat.out" 2>"$TMP/run.err" \
    || fail "universal hello did not run"
  cmp -s examples/01_hello.out "$TMP/fat.out" \
    || fail "universal hello output differs"

  cp examples/25_spawn.sd "$TMP/spawn.sd"
  make_fat spawn
  "$TMP/spawn_fat" >"$TMP/uspawn.out" 2>"$TMP/run.err" \
    || fail "universal spawn program did not run"
  cmp -s examples/25_spawn.out "$TMP/uspawn.out" \
    || fail "universal spawn output differs"

  cp examples/26_spawn_buffer.sd "$TMP/spawnbuf.sd"
  make_fat spawnbuf
  "$TMP/spawnbuf_fat" >"$TMP/uspawnbuf.out" 2>"$TMP/run.err" \
    || fail "universal bytes-task program did not run"
  cmp -s examples/26_spawn_buffer.out "$TMP/uspawnbuf.out" \
    || fail "universal bytes-task output differs"

  cat >"$TMP/ufile.sd" <<'EOF'
fn main() {
  write_file("uni.txt", "universal file\n");
  let s = read_file("uni.txt");
  print(len(s));
  print(s);
}
EOF
  make_fat ufile
  mkdir -p "$TMP/uni" || fail "mkdir unifailed"
  (cd "$TMP/uni" && "$TMP/ufile_fat" >"$TMP/ufile.out" 2>"$TMP/run.err") \
    || fail "universal file program did not run"
  printf '15\nuniversal file\n\n' >"$TMP/ufile.expected"
  cmp -s "$TMP/ufile.expected" "$TMP/ufile.out" \
    || fail "universal file output differs"

  # The socket form the arm64 translator gate proves: address bytes, then
  # listen/connect/accept in one process (the kernel queues the connect). A
  # second port keeps this run out of the thin pair's TIME_WAIT window.
  PORT2=$((PORT + 1))
  cat >"$TMP/uloop.sd" <<EOF
fn main() {
  let address = buffer(4);
  address[0] = 127;
  address[3] = 1;
  match net_listen(address, $PORT2) {
    Result.Ok(listener) => {
      match net_connect(address, $PORT2) {
        Result.Ok(client) => {
          match net_accept(listener) {
            Result.Ok(server) => {
              let sent = write(client, "ping");
              if sent != 4 { die("short write"); }
              print(net_read(server, 4));
              close(server);
            }
            Result.Err(e) => { die("accept: " + e); }
          }
          close(client);
        }
        Result.Err(e) => { die("connect: " + e); }
      }
      close(listener);
    }
    Result.Err(e) => { die("listen: " + e); }
  }
}
EOF
  make_fat uloop
  "$TMP/uloop_fat" >"$TMP/uloop.out" 2>"$TMP/uloop.err" \
    || fail "universal loopback socket program did not run"
  printf 'ping\n' >"$TMP/uloop.expected"
  cmp -s "$TMP/uloop.expected" "$TMP/uloop.out" \
    || fail "universal loopback socket output differs"
  UNIVERSAL="universal hello+spawn+bytes+file+socket"
else
  UNIVERSAL="universal binaries skipped (needs arm64 + lipo)"
fi

# The checker path and the target's refusals share the front end with the writer.
"$SEED0" compiler/seedc.sd -- --check examples/01_hello.sd \
  >"$TMP/check.log" 2>&1 || fail "the checker path regressed"

# ---- try_read_file_beneath: per-component openat(O_NOFOLLOW). A valid read
# inside the root works; '..', an absolute path and symlinks that point outside
# are refused.
mkdir -p "$TMP/beneath/root/sub" "$TMP/beneath/outside" || fail "mkdir beneath failed"
printf 'inside\n' >"$TMP/beneath/root/ok.txt"
printf 'nested\n' >"$TMP/beneath/root/sub/nested.txt"
printf 'secret\n' >"$TMP/beneath/outside/secret.txt"
ln -s "$TMP/beneath/outside/secret.txt" "$TMP/beneath/root/escape" || fail "symlink failed"
ln -s "$TMP/beneath/outside" "$TMP/beneath/root/escdir" || fail "dir symlink failed"
cat >"$TMP/beneath.sd" <<EOF
fn main() {
  match try_read_file_beneath("$TMP/beneath/root", "ok.txt") {
    Result.Ok(s) => { print(len(s)); print(s); }
    Result.Err(e) => { print("err"); }
  }
  match try_read_file_beneath("$TMP/beneath/root", "sub/nested.txt") {
    Result.Ok(s) => { print(len(s)); print(s); }
    Result.Err(e) => { print("err"); }
  }
  match try_read_file_beneath("$TMP/beneath/root", "../outside/secret.txt") {
    Result.Ok(s) => { print("LEAK"); }
    Result.Err(e) => { print("blocked"); }
  }
  match try_read_file_beneath("$TMP/beneath/root", "/etc/hosts") {
    Result.Ok(s) => { print("LEAK"); }
    Result.Err(e) => { print("blocked"); }
  }
  match try_read_file_beneath("$TMP/beneath/root", "escape") {
    Result.Ok(s) => { print("LEAK"); }
    Result.Err(e) => { print("blocked"); }
  }
  match try_read_file_beneath("$TMP/beneath/root", "escdir/secret.txt") {
    Result.Ok(s) => { print("LEAK"); }
    Result.Err(e) => { print("blocked"); }
  }
}
EOF
compile_signed "$TMP/beneath.sd" "$TMP/m5_beneath"
"$TMP/m5_beneath" >"$TMP/beneath.out" 2>"$TMP/run.err" || fail "beneath program did not run"
printf '7\ninside\n\n7\nnested\n\nblocked\nblocked\nblocked\nblocked\n' >"$TMP/beneath.expected"
cmp -s "$TMP/beneath.expected" "$TMP/beneath.out" || {
  echo "macos-x86-64-smoke: beneath expected:" >&2
  sed 's/^/  /' "$TMP/beneath.expected" >&2
  echo "macos-x86-64-smoke: beneath got:" >&2
  sed 's/^/  /' "$TMP/beneath.out" >&2
  fail "try_read_file_beneath output differs"
}







cat >"$TMP/args.sd" <<'EOF'
fn main() {
  let a = args();
  print(len(a));
  print(get(ref a, 0));
  print(get(ref a, 1));
}
EOF
compile_signed "$TMP/args.sd" "$TMP/m5_args"
"$TMP/m5_args" alpha beta >"$TMP/args.out" 2>"$TMP/run.err" \
  || fail "args() program did not run"
printf '2\nalpha\nbeta\n' >"$TMP/args.expected"
cmp -s "$TMP/args.expected" "$TMP/args.out" \
  || fail "args() output differs"

echo "macos-x86-64-smoke: ok (01_hello, 02_fib, 03_structs, 04_memory_scope, 08_arrays, 09_strings, file I/O, arena growth, TCP loopback, FFI abs/bind table, tasks (int/bytes/parallel for), raw syscall, accept_wait_signal, read_dir, args, beneath, $UNIVERSAL, load commands, in-writer signature, checker, out-of-scope refusals)"
