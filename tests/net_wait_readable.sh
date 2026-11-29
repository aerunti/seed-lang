#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SEED0="${1:-$ROOT/bootstrap/seed0}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
port=$((42000 + $$ % 10000))
(cd "$ROOT" && "$SEED0" compiler/seedc.sd -- \
  "$ROOT/tests/net_wait_readable.sd" "$TMP/probe") >/dev/null
chmod +x "$TMP/probe"
python3 - "$TMP/probe" "$port" "$TMP/marker" <<'PY'
import socket, subprocess, sys, time
program, port, marker = sys.argv[1], int(sys.argv[2]), sys.argv[3]
p = subprocess.Popen([program, str(port), marker], stdout=subprocess.PIPE,
                     stderr=subprocess.PIPE, text=True)
def wait_for(value):
    for _ in range(200):
        try:
            if open(marker).read() == value:
                return
        except FileNotFoundError:
            pass
        if p.poll() is not None:
            raise RuntimeError("poll program exited early: " + p.stderr.read())
        time.sleep(.01)
    raise RuntimeError("poll program did not reach " + value)
wait_for("control")
with socket.create_connection(("127.0.0.1", port + 1), timeout=2):
    pass
wait_for("main")
with socket.create_connection(("127.0.0.1", port), timeout=2):
    pass
out, err = p.communicate(timeout=5)
if p.returncode != 0 or out != "ok\n":
    raise RuntimeError("poll program failed: rc=%d out=%r err=%r" %
                       (p.returncode, out, err))
PY
echo "ok net_wait_readable timeout and descriptor masks"
