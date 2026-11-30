#!/usr/bin/env bash
# macos_arm64_tls.sh - native arm64 OpenSSL (libssl) gate.
#
# Compiles a Seed HTTPS client that imports the seed-libs `http_tls.sd`
# adapter, signs it ad hoc and runs a real TLS 1.2/1.3 handshake against a
# local Python (OpenSSL) server with a private CA.  This exercises the macOS
# mapping of the Linux SONAMEs `libssl.so.3`/`libcrypto.so.3` to Homebrew
# OpenSSL 3, the dyld binds for the `SSL_*` symbols and the socket + poll
# runtime path, rather than only resolving the symbols at load time.
#
# The gate is skipped when the seed-libs checkout, python3 or an OpenSSL CLI
# is missing; on a machine without Homebrew OpenSSL the adapter has no
# provider, so that is a documented skip rather than a failure.
set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
LIBS="$ROOT/../seed-libs"
cd "$ROOT" || exit 1

if [ "$(uname -s)" != "Darwin" ] || [ "$(uname -m)" != "arm64" ]; then
  echo "macos-arm64-tls: skipped (requires macOS arm64)"
  exit 0
fi
if [ ! -f "$LIBS/http/src/http_tls.sd" ]; then
  echo "macos-arm64-tls: skipped (sibling seed-libs http package not found)"
  exit 0
fi
if ! command -v python3 >/dev/null 2>&1; then
  echo "macos-arm64-tls: skipped (python3 required to host the TLS peer)"
  exit 0
fi
command -v codesign >/dev/null 2>&1 || { echo "macos-arm64-tls: codesign required" >&2; exit 1; }

OSSL=""
for cand in /opt/homebrew/opt/openssl@3/bin/openssl \
            /usr/local/opt/openssl@3/bin/openssl \
            openssl; do
  if command -v "$cand" >/dev/null 2>&1; then OSSL="$cand"; break; fi
done
if [ -z "$OSSL" ]; then
  echo "macos-arm64-tls: skipped (openssl CLI required to mint a test CA)"
  exit 0
fi
if [ ! -f /opt/homebrew/opt/openssl@3/lib/libssl.3.dylib ] &&
   [ ! -f /usr/local/opt/openssl@3/lib/libssl.3.dylib ]; then
  echo "macos-arm64-tls: skipped (Homebrew OpenSSL 3 provider not installed)"
  exit 0
fi

TMP=$(mktemp -d "${TMPDIR:-/tmp}/seed-arm64-tls.XXXXXX") || exit 1
SERVER_PID=""
cleanup() {
  if [ -n "$SERVER_PID" ]; then
    kill "$SERVER_PID" 2>/dev/null || true
    wait "$SERVER_PID" 2>/dev/null || true
  fi
  rm -rf "$TMP"
}
trap cleanup EXIT

if ! make -C bootstrap seed0 >"$TMP/bootstrap.log" 2>&1; then
  echo "macos-arm64-tls: bootstrap failed" >&2
  sed 's/^/  /' "$TMP/bootstrap.log" >&2
  exit 1
fi
SEED0="$ROOT/bootstrap/seed0"

# A CA and a leaf for localhost/127.0.0.1.  -addext is OpenSSL 1.1.1+; when the
# system LibreSSL is the only CLI, the request still carries the SAN through a
# config file.
mint() {
  "$OSSL" req -x509 -newkey rsa:2048 -nodes -keyout "$TMP/ca.key" \
    -out "$TMP/ca.pem" -days 2 -subj "/CN=Seed macOS test CA" \
    -addext "basicConstraints=critical,CA:TRUE" \
    -addext "keyUsage=critical,keyCertSign,cRLSign" >/dev/null 2>&1 || return 1
  "$OSSL" req -newkey rsa:2048 -nodes -keyout "$TMP/server.key" \
    -out "$TMP/server.csr" -subj "/CN=localhost" >/dev/null 2>&1 || return 1
  printf '%s\n' 'subjectAltName=DNS:localhost,IP:127.0.0.1' \
    'extendedKeyUsage=serverAuth' \
    'keyUsage=digitalSignature,keyEncipherment' >"$TMP/server.ext"
  "$OSSL" x509 -req -in "$TMP/server.csr" -CA "$TMP/ca.pem" \
    -CAkey "$TMP/ca.key" -CAcreateserial -out "$TMP/server.pem" \
    -days 2 -extfile "$TMP/server.ext" >/dev/null 2>&1 || return 1
}
if ! mint; then
  echo "macos-arm64-tls: skipped (this openssl CLI cannot mint the test chain)"
  exit 0
fi

# http.server's default server_bind calls getfqdn(host), which can block on a
# sandboxed resolver; bind directly and keep the name local.
cat >"$TMP/server.py" <<'PY'
import http.server, pathlib, socketserver, ssl, sys
root = pathlib.Path(sys.argv[1])
class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        body = b"ok"
        self.send_response(200)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Connection", "close")
        self.end_headers()
        self.wfile.write(body)
    def log_message(self, *a):
        pass
class Server(socketserver.ThreadingMixIn, http.server.HTTPServer):
    daemon_threads = True
    def server_bind(self):
        socketserver.TCPServer.server_bind(self)
        self.server_name = "localhost"
        self.server_port = self.server_address[1]
    def get_request(self):
        while True:
            sock, addr = super().get_request()
            try:
                return self.ctx.wrap_socket(sock, server_side=True), addr
            except ssl.SSLError:
                sock.close()
ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
ctx.load_cert_chain(root / "server.pem", root / "server.key")
srv = Server(("127.0.0.1", 0), Handler)
srv.ctx = ctx
(root / "port").write_text(str(srv.server_address[1]))
srv.serve_forever()
PY

python3 "$TMP/server.py" "$TMP" >"$TMP/server.log" 2>&1 &
SERVER_PID=$!
i=0
while [ "$i" -lt 200 ]; do
  [ -s "$TMP/port" ] && break
  kill -0 "$SERVER_PID" 2>/dev/null || break
  sleep 0.05
  i=$((i + 1))
done
if [ ! -s "$TMP/port" ]; then
  echo "macos-arm64-tls: FAIL — TLS peer did not start" >&2
  sed 's/^/  /' "$TMP/server.log" >&2
  exit 1
fi

# The probe lives in $TMP and reaches the adapter through a symlink so no
# file is written into the seed-libs checkout.
ln -sfn "$LIBS" "$TMP/libs"
cat >"$TMP/probe.sd" <<'EOF'
import "libs/http/src/http_tls.sd";

fn main() {
  let arguments = args();
  let loopback = buffer(4);
  loopback[0] = 127;
  loopback[1] = 0;
  loopback[2] = 0;
  loopback[3] = 1;
  let port = int(get(ref arguments, 0));
  let ca_file = get(ref arguments, 1);
  let response = http_tls_get_ipv4_with_ca(loopback, port, "localhost",
                                            "/ok", ca_file);
  if http_response_ok(response) && response.status == 200 &&
     response.body == "ok" {
    print("ok");
  } else {
    print("FAIL " + response.error);
  }
}
EOF

if ! "$SEED0" compiler/seedc.sd -- "$TMP/probe.sd" "$TMP/probe" macos-arm64 \
     >"$TMP/probe.build" 2>&1; then
  echo "macos-arm64-tls: FAIL — adapter did not compile" >&2
  sed 's/^/  /' "$TMP/probe.build" | head -6 >&2
  exit 1
fi
chmod +x "$TMP/probe"
codesign --force --sign - "$TMP/probe" >/dev/null 2>&1

if ! otool -L "$TMP/probe" | grep -q 'libssl.3.dylib'; then
  echo "macos-arm64-tls: FAIL — the binary does not link libssl" >&2
  otool -L "$TMP/probe" | sed 's/^/  /' >&2
  exit 1
fi

out=$(cd "$TMP" && perl -e 'alarm 60; exec @ARGV' ./probe \
        "$(cat "$TMP/port")" "$TMP/ca.pem" 2>"$TMP/probe.err")
rc=$?
if [ "$rc" -ne 0 ] || [ "$out" != "ok" ]; then
  echo "macos-arm64-tls: FAIL — handshake rc=$rc out=$out $(head -c 120 "$TMP/probe.err")" >&2
  exit 1
fi

echo "macos-arm64-tls: ok (OpenSSL 3 handshake through http_tls against a verified CA)"
