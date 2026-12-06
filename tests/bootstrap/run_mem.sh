#!/bin/sh
# P2 memory-proportionality probe: the allocation-heavy loop must produce
# the recorded golden value file and keep peak RSS under MEM_LIMIT_KB
# (default 65536 = 64 MiB). 200k rounds allocate ~100 MB of temporaries;
# if destruction regressed, RSS would blow the limit. The peak comes from
# /proc VmHWM — the kernel's high-water mark — sampled until the process
# exits.
set -u
cd "$(dirname "$0")/../.." || exit 1
SEED0=${SEED0_BIN:-bootstrap/seed0}
LIMIT=${MEM_LIMIT_KB:-65536}
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

"$SEED0" tests/bootstrap/mem/m_loop_heavy.sd -- "$TMP/o1" &
pid=$!
peak=0
while kill -0 "$pid" 2>/dev/null; do
    v=$(awk '/VmHWM/{print $2}' "/proc/$pid/status" 2>/dev/null)
    if [ -n "$v" ] && [ "$v" -gt "$peak" ]; then
        peak=$v
    fi
    sleep 0.05
done
wait "$pid"
rc=$?
[ "$rc" = 0 ] || { echo "FAIL: mem probe rc=$rc"; exit 1; }
if [ "$peak" -ge "$LIMIT" ]; then
    echo "FAIL: mem probe peak RSS ${peak} KB >= limit ${LIMIT} KB"
    exit 1
fi
cmp -s "$TMP/o1" tests/bootstrap/goldens/m_loop_heavy.file || {
    echo "FAIL: mem probe output differs from golden"; exit 1; }
echo "seed0 mem probe: OK (peak ${peak} KB)"
