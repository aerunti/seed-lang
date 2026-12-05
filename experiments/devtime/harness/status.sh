#!/usr/bin/env bash
# Mostra o estado das implementações: build presente, casos e perf.
# Uso: harness/status.sh [lang...]   (padrão: todas)
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/.." && pwd)
if [ $# -gt 0 ]; then LANGS="$*"; else LANGS="c go rust seed"; fi
for lang in $LANGS; do
  bin="$ROOT/impl/$lang/logstats"
  if [ ! -x "$bin" ]; then
    printf '%-5s  NO BINARY\n' "$lang"
    continue
  fi
  out=$(bash "$HERE/run_all.sh" "$bin" 2>&1 | tail -1)
  perf=$(bash "$HERE/perf.sh" "$bin" 2>&1 | tail -1)
  printf '%-5s  %-24s  %s\n' "$lang" "$out" "$perf"
done
