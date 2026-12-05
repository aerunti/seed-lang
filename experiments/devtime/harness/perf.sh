#!/usr/bin/env bash
# Verificação de desempenho com 100k linhas válidas.
# Compara com spec/perf.expected. Uso: harness/perf.sh <binário>
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
SPEC=$(cd "$HERE/../spec" && pwd)
BIN=$(readlink -f "$1")
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

python3 - "$TMP/big.log" <<'PY'
import sys
levels = ["INFO", "WARN", "DEBUG", "ERROR"]
with open(sys.argv[1], "w", encoding="utf-8", newline="\n") as f:
    for i in range(100000):
        f.write("2026-01-01 %02d:%02d:%02d %s message %d\n" % (
            (i // 3600) % 24, (i // 60) % 60, i % 60, levels[i % 4], i % 500))
PY

( cd "$TMP" && "$BIN" --file big.log --top 3 > got.out 2>err.txt )
RC=$?
if [ "$RC" -ne 0 ]; then echo "FAIL perf: exit $RC"; sed -n '1,5p' "$TMP/err.txt"; exit 1; fi
cmp -s "$SPEC/perf.expected" "$TMP/got.out" || { echo "FAIL perf: output differs"; diff -u "$SPEC/perf.expected" "$TMP/got.out" | head -20; exit 1; }

best=999999
for i in 1 2 3; do
  start=$(date +%s%N)
  ( cd "$TMP" && "$BIN" --file big.log --top 3 > /dev/null 2>&1 )
  end=$(date +%s%N)
  ms=$(( (end - start) / 1000000 ))
  [ "$ms" -lt "$best" ] && best=$ms
done
echo "perf best_ms=$best"
if [ "$best" -ge 5000 ]; then echo "FAIL perf: >= 5000 ms"; exit 1; fi
echo "PASS perf"
