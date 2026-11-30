#!/usr/bin/env bash
# macos_arm64_net.sh - native arm64 socket gate.
#
# Builds a small loopback client/server with the compiler-owned Mach-O backend
# and checks that Darwin socket/sockaddr translation works end to end.  It is
# independent of the Linux x86-64 gates.
set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT" || exit 1

if [ "$(uname -s)" != "Darwin" ] || [ "$(uname -m)" != "arm64" ]; then
  echo "macos-arm64-net: skipped (requires macOS arm64)"
  exit 0
fi
command -v codesign >/dev/null 2>&1 || { echo "macos-arm64-net: codesign required" >&2; exit 1; }

TMP=$(mktemp -d "${TMPDIR:-/tmp}/seed-arm64-net.XXXXXX") || exit 1
trap 'rm -rf "$TMP"' EXIT

if ! make -C bootstrap seed0 >"$TMP/bootstrap.log" 2>&1; then
  echo "macos-arm64-net: bootstrap failed" >&2
  sed 's/^/  /' "$TMP/bootstrap.log" >&2
  exit 1
fi
SEED0="$ROOT/bootstrap/seed0"

# Pick a free high port so parallel gates do not collide.
PORT=$(( 46000 + ($$ % 1000) ))

cat >"$TMP/net.sd" <<EOF
fn main() {
  let address = buffer(4);
  address[0] = 127;
  address[3] = 1;
  match net_listen(address, $PORT) {
    Result.Ok(listener) => {
      match net_connect(address, $PORT) {
        Result.Ok(client) => {
          match net_accept(listener) {
            Result.Ok(server) => {
              let sent = write(client, "ping");
              if sent != 4 { die("short write"); }
              let got = net_read(server, 4);
              print(got);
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

out="$TMP/net"
if ! "$SEED0" compiler/seedc.sd -- "$TMP/net.sd" "$out" macos-arm64 >"$TMP/build.log" 2>&1; then
  echo "macos-arm64-net: compile failed" >&2
  sed 's/^/  /' "$TMP/build.log" | head -5 >&2
  exit 1
fi
chmod +x "$out" || { echo "macos-arm64-net: chmod failed" >&2; exit 1; }
if ! codesign --force --sign - "$out" >/dev/null 2>&1; then
  echo "macos-arm64-net: codesign failed" >&2
  exit 1
fi

perl -e 'alarm 10; exec @ARGV' "$out" >"$TMP/actual" 2>"$TMP/err"
rc=$?
if [ "$rc" -ne 0 ]; then
  echo "macos-arm64-net: run rc=$rc $(head -c 120 "$TMP/err")" >&2
  exit 1
fi
if [ "$(cat "$TMP/actual")" != "ping" ]; then
  echo "macos-arm64-net: output differs: $(cat "$TMP/actual")" >&2
  exit 1
fi

echo "macos-arm64-net: ok (listen, connect, accept, write, read, close)"
