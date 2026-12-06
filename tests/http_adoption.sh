#!/usr/bin/env bash
# HTTP adoption gate: a Seed server built from the http library and the new
# container surface (List[List[int]], Map[string,List[int]], import as) serves
# one loopback response; the client checks status and body.
set -u
set -o pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SEEDC="${SEEDC:-${1:-$ROOT/.build/seedc}}"
TARGET="${SEED_TEST_TARGET:-}"
if [ ! -d "$ROOT/../seed-libs/http/src" ]; then
  echo "http-adoption: skipped (../seed-libs/http not present)"
  exit 0
fi
[ -x "$SEEDC" ] || { echo "http-adoption: missing compiler $SEEDC" >&2; exit 1; }
TMP="$(mktemp -d)" || exit 1
SERVER_PID=""
cleanup() {
  local rc=$?
  if [ -n "$SERVER_PID" ]; then
    kill "$SERVER_PID" 2>/dev/null || true
    wait "$SERVER_PID" 2>/dev/null || true
  fi
  if [ "$rc" -ne 0 ] && [ -f "$TMP/server.log" ]; then
    cat "$TMP/server.log" >&2
  fi
  rm -rf "$TMP"
  return "$rc"
}
trap cleanup EXIT

mode=()
[ -n "$TARGET" ] && mode=("$TARGET")
if ! "$SEEDC" "$ROOT/tests/http_adoption/server.sd" "$TMP/server" "${mode[@]}" \
     2>"$TMP/compile.err"; then
  echo "http-adoption: FAIL (compile)" >&2
  cat "$TMP/compile.err" >&2
  exit 1
fi
chmod +x "$TMP/server"
if command -v codesign >/dev/null 2>&1; then
  codesign --force --sign - "$TMP/server" >/dev/null 2>&1 || true
fi

port=$(( (RANDOM % 10000) + 30000 ))
"$TMP/server" "$port" >"$TMP/server.log" 2>&1 &
SERVER_PID=$!

connected=0
i=0
while [ "$i" -lt 100 ]; do
  if { exec 3<>"/dev/tcp/127.0.0.1/$port"; } 2>/dev/null; then
    connected=1
    break
  fi
  sleep 0.05
  i=$((i + 1))
done
if [ "$connected" -ne 1 ]; then
  echo "http-adoption: FAIL (server did not listen on $port)" >&2
  exit 1
fi

printf 'GET /adopt HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n' >&3
response="$(cat <&3)"
exec 3<&-
wait "$SERVER_PID" || true
SERVER_PID=""

if ! printf '%s' "$response" | grep -q 'HTTP/1.1 200'; then
  echo "http-adoption: FAIL (missing 200): $response" >&2
  exit 1
fi
if ! printf '%s' "$response" | grep -q '"sum":13'; then
  echo "http-adoption: FAIL (body): $response" >&2
  exit 1
fi
echo "http-adoption: ok (200, {\"sum\":13})"
