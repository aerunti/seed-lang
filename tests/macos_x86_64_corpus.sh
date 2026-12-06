#!/usr/bin/env bash
# macos_x86_64_corpus.sh - the shared 293-case corpus on the x86-64 Mach-O,
# plus the surfaces the shared corpus does not exercise: args(), read_dir(),
# a UDP exchange and net_accept_wait (accept4).
#
# Same case list, goldens, refusals and runtime errors as the Linux gate; the
# runner builds every case with the compiler-owned x86-64 writer and runs it
# natively on Intel or through Rosetta 2 on Apple Silicon. Every case runs; the
# runner keeps an empty skip list so a future gap is named rather than hidden.
set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT" || exit 1

if [ "$(uname -s)" != "Darwin" ]; then
  echo "macos-x86-64-corpus: skipped (requires macOS)"
  exit 0
fi
if [ "$(uname -m)" = "arm64" ]; then
  if ! arch -x86_64 /usr/bin/true >/dev/null 2>&1; then
    echo "macos-x86-64-corpus: skipped (requires Rosetta 2 on Apple Silicon)"
    exit 0
  fi
fi
command -v file >/dev/null 2>&1 || {
  echo "macos-x86-64-corpus: file is required" >&2
  exit 1
}

export SEED_TEST_TARGET=macos-x86-64
APP="$ROOT/.build/seed_native"
[ -x "$ROOT/.build/seedc" ] || { echo "macos-x86-64-corpus: .build/seedc is required" >&2; exit 1; }
if [ ! -x "$APP" ]; then
  "$ROOT/.build/seedc" "$ROOT/tools/seed/seed_native.sd" "$APP" macos-arm64 || exit 1
  chmod +x "$APP"
  codesign --force --sign - "$APP" >/dev/null 2>&1 || true
fi
SEED_ROOT="$ROOT" SEEDC="$ROOT/.build/seedc" "$APP"
rc=$?
[ "$rc" -eq 0 ] || exit "$rc"

TMP=$(mktemp -d "${TMPDIR:-/tmp}/seed-x64-corpus.XXXXXX") || exit 1
trap 'rm -rf "$TMP"' EXIT
if ! make -C "$ROOT/bootstrap" seed0 >"$TMP/bootstrap.log" 2>&1; then
  echo "macos-x86-64-corpus: bootstrap failed" >&2
  sed 's/^/  /' "$TMP/bootstrap.log" >&2
  exit 1
fi
SEED0="$ROOT/bootstrap/seed0"
fail() {
  echo "macos-x86-64-corpus: FAIL - $1" >&2
  [ -f "$TMP/compile.log" ] && sed 's/^/  /' "$TMP/compile.log" >&2
  exit 1
}

cat >"$TMP/args.sd" <<'EOF'
fn main() {
  let a = args();
  print(len(a));
  print(get(ref a, 0));
  print(get(ref a, 1));
}
EOF
"$SEED0" compiler/seedc.sd -- "$TMP/args.sd" "$TMP/args" macos-x86-64 \
  >"$TMP/compile.log" 2>&1 || fail "args() program did not compile"
chmod +x "$TMP/args"
"$TMP/args" alpha beta >"$TMP/args.out" 2>"$TMP/args.err" \
  || fail "args() program did not run"
printf '2\nalpha\nbeta\n' >"$TMP/args.expected"
cmp -s "$TMP/args.expected" "$TMP/args.out" \
  || fail "args() output differs"

# ---- raw syscall() through the BSD trampoline (open/close + unknown service)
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
"$SEED0" compiler/seedc.sd -- "$TMP/syscall.sd" "$TMP/syscall" macos-x86-64 \
  >"$TMP/compile.log" 2>&1 || fail "raw syscall program did not compile"
chmod +x "$TMP/syscall"
"$TMP/syscall" >"$TMP/syscall.out" 2>"$TMP/syscall.err" \
  || fail "raw syscall program did not run"
printf 'true\n0\n-38\n' >"$TMP/syscall.expected"
cmp -s "$TMP/syscall.expected" "$TMP/syscall.out" \
  || fail "raw syscall output differs"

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
"$SEED0" compiler/seedc.sd -- "$TMP/readdir.sd" "$TMP/readdir" macos-x86-64 \
  >"$TMP/compile.log" 2>&1 || fail "read_dir program did not compile"
chmod +x "$TMP/readdir"
"$TMP/readdir" >"$TMP/readdir.out" 2>"$TMP/readdir.err" \
  || fail "read_dir program did not run"
printf 'b.txt\t0\tf\na.txt\t3\tf\n\n' >"$TMP/readdir.expected"
cmp -s "$TMP/readdir.expected" "$TMP/readdir.out" \
  || fail "read_dir output differs"

# ---- try_read_file_beneath: containment via per-component openat ----
mkdir -p "$TMP/broot/sub" "$TMP/boutside" || fail "mkdir beneath failed"
printf 'inside\n' >"$TMP/broot/ok.txt"
printf 'nested\n' >"$TMP/broot/sub/nested.txt"
printf 'secret\n' >"$TMP/boutside/secret.txt"
ln -s "$TMP/boutside/secret.txt" "$TMP/broot/escape" || fail "beneath symlink failed"
ln -s "$TMP/boutside" "$TMP/broot/escdir" || fail "beneath dir symlink failed"
cat >"$TMP/beneath.sd" <<EOF
fn main() {
  match try_read_file_beneath("$TMP/broot", "ok.txt") {
    Result.Ok(s) => { print(len(s)); print(s); }
    Result.Err(e) => { print("err"); }
  }
  match try_read_file_beneath("$TMP/broot", "sub/nested.txt") {
    Result.Ok(s) => { print(len(s)); print(s); }
    Result.Err(e) => { print("err"); }
  }
  match try_read_file_beneath("$TMP/broot", "../boutside/secret.txt") {
    Result.Ok(s) => { print("LEAK"); }
    Result.Err(e) => { print("blocked"); }
  }
  match try_read_file_beneath("$TMP/broot", "/etc/hosts") {
    Result.Ok(s) => { print("LEAK"); }
    Result.Err(e) => { print("blocked"); }
  }
  match try_read_file_beneath("$TMP/broot", "escape") {
    Result.Ok(s) => { print("LEAK"); }
    Result.Err(e) => { print("blocked"); }
  }
  match try_read_file_beneath("$TMP/broot", "escdir/secret.txt") {
    Result.Ok(s) => { print("LEAK"); }
    Result.Err(e) => { print("blocked"); }
  }
}
EOF
"$SEED0" compiler/seedc.sd -- "$TMP/beneath.sd" "$TMP/beneath" macos-x86-64 \
  >"$TMP/compile.log" 2>&1 || fail "beneath program did not compile"
chmod +x "$TMP/beneath"
"$TMP/beneath" >"$TMP/beneath.out" 2>"$TMP/beneath.err" \
  || fail "beneath program did not run"
printf '7\ninside\n\n7\nnested\n\nblocked\nblocked\nblocked\nblocked\n' >"$TMP/beneath.expected"
cmp -s "$TMP/beneath.expected" "$TMP/beneath.out" \
  || fail "beneath output differs"

PORT=$(( 43000 + ($$ % 500) ))
cat >"$TMP/udp.sd" <<EOF
fn main() {
  let a = buffer(4);
  a[0] = 127;
  a[3] = 1;
  let p = buffer(4);
  p[0] = 112; p[1] = 105; p[2] = 110; p[3] = 103;
  match net_udp_exchange(a, $PORT, p, 16) {
    Result.Ok(r) => { print(len(r)); print(r); }
    Result.Err(e) => { print("err"); }
  }
}
EOF
"$SEED0" compiler/seedc.sd -- "$TMP/udp.sd" "$TMP/udp" macos-x86-64 \
  >"$TMP/compile.log" 2>&1 || fail "UDP program did not compile"
chmod +x "$TMP/udp"
if command -v python3 >/dev/null 2>&1; then
  cat >"$TMP/udp_server.py" <<'PY'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(("127.0.0.1", int(sys.argv[1])))
open(sys.argv[2], "w").close()
s.settimeout(10)
data, addr = s.recvfrom(64)
s.sendto(b"pong", addr)
s.close()
PY
  rm -f "$TMP/udp-ready"
  python3 "$TMP/udp_server.py" "$PORT" "$TMP/udp-ready" &
  upid=$!
  i=0
  while [ ! -f "$TMP/udp-ready" ] && [ "$i" -lt 100 ]; do
    sleep 0.05
    i=$((i + 1))
  done
  "$TMP/udp" >"$TMP/udp.out" 2>"$TMP/udp.err" || {
    kill "$upid" 2>/dev/null
    fail "UDP program did not run"
  }
  kill "$upid" 2>/dev/null
  wait "$upid" 2>/dev/null
  printf '4\npong\n' >"$TMP/udp.expected"
  cmp -s "$TMP/udp.expected" "$TMP/udp.out" || fail "UDP output differs"
  UDP_EXTRA="udp"
else
  UDP_EXTRA="udp skipped (no python3)"
fi

# accept4 through net_accept_wait: a second idle listener is the shutdown fd
# (poll watches both; only the first becomes readable).
cat >"$TMP/awserver.sd" <<EOF
fn main() {
  match net_listen($PORT) {
    Result.Ok(l) => {
      match net_listen($((PORT + 1))) {
        Result.Ok(sd) => {
          match net_accept_wait(l, sd) {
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
    Result.Err(e) => { print(0 - 4); }
  }
}
EOF
cat >"$TMP/awclient.sd" <<EOF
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
"$SEED0" compiler/seedc.sd -- "$TMP/awserver.sd" "$TMP/awserver" macos-x86-64 \
  >"$TMP/compile.log" 2>&1 || fail "accept_wait server did not compile"
"$SEED0" compiler/seedc.sd -- "$TMP/awclient.sd" "$TMP/awclient" macos-x86-64 \
  >"$TMP/compile.log" 2>&1 || fail "accept_wait client did not compile"
chmod +x "$TMP/awserver" "$TMP/awclient"
"$TMP/awserver" >"$TMP/aws.out" 2>"$TMP/aws.err" &
aspid=$!
sleep 1
"$TMP/awclient" >"$TMP/awc.out" 2>"$TMP/awc.err" || {
  kill "$aspid" 2>/dev/null
  fail "accept_wait client did not run"
}
i=0
while kill -0 "$aspid" 2>/dev/null && [ "$i" -lt 100 ]; do
  sleep 0.1
  i=$((i + 1))
done
kill "$aspid" 2>/dev/null
wait "$aspid" 2>/dev/null
printf 'ping\n4\n' >"$TMP/aws.expected"
printf '4\npong\n' >"$TMP/awc.expected"
cmp -s "$TMP/aws.expected" "$TMP/aws.out" || fail "accept_wait server output differs"
cmp -s "$TMP/awc.expected" "$TMP/awc.out" || fail "accept_wait client output differs"

# ---- net_accept_wait_signal: the third fd is a readable handle. On Linux it
# is a signalfd; on Darwin the caller supplies a listener/pipe. Check the
# accept, shutdown and signal arms in one process.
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
"$SEED0" compiler/seedc.sd -- "$TMP/sigwait.sd" "$TMP/sigwait" macos-x86-64 \
  >"$TMP/compile.log" 2>&1 || fail "net_accept_wait_signal program did not compile"
chmod +x "$TMP/sigwait"
"$TMP/sigwait" >"$TMP/sigwait.out" 2>"$TMP/sigwait.err" \
  || fail "net_accept_wait_signal program did not run"
printf 'hi\n-1\n-1\n' >"$TMP/sigwait.expected"
cmp -s "$TMP/sigwait.expected" "$TMP/sigwait.out" \
  || fail "net_accept_wait_signal output differs"

echo "macos-x86-64-corpus: ok (293-case shared corpus, args, syscall, read_dir, beneath, $UDP_EXTRA, accept_wait, accept_wait_signal)"
