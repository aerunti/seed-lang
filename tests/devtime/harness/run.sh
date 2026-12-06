#!/usr/bin/env bash
# Compila e verifica uma ou mais implementações.
# Uso: harness/run.sh [lang...]   (padrão: seed)
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/.." && pwd)
if [ $# -gt 0 ]; then LANGS="$*"; else LANGS="seed"; fi

rc=0
for lang in $LANGS; do
  echo "== $lang =="
  impl="$ROOT/impl/$lang"
  if [ ! -d "$impl" ]; then echo "missing $impl"; rc=1; continue; fi
  ( cd "$impl" && BUILD_CLEAN=1 bash build.sh ) || { echo "BUILD FAIL $lang"; rc=1; continue; }
  bash "$HERE/run_all.sh" "$impl/logstats" || rc=1
  bash "$HERE/perf.sh" "$impl/logstats" || rc=1
done
exit "$rc"
