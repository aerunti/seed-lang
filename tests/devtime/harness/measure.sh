#!/usr/bin/env bash
# Mede build frio/quente, suíte de aceitação, desempenho e LOC de uma
# implementação. Uso: harness/measure.sh <c|go|rust|seed>
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd)
LANG_=$1
IMPL="$ROOT/impl/$LANG_"
OUT=${TMPDIR:-/tmp}
STAMP=$(date +%Y%m%d-%H%M%S)
LOG="$OUT/seed-devtime-$LANG_-$STAMP.log"

if [ ! -d "$IMPL" ]; then echo "missing $IMPL" >&2; exit 2; fi

ts() { date +%s%N; }
ms() { echo $(( ($2 - $1) / 1000000 )); }

{
  echo "lang=$LANG_ date=$(date -Is)"
  [ -f "$IMPL/build.sh" ] || { echo "missing build.sh"; exit 3; }

  s=$(ts); ( cd "$IMPL" && BUILD_CLEAN=1 bash build.sh ) > "$OUT/build-$LANG_-cold-$STAMP.log" 2>&1; rc=$?; e=$(ts)
  echo "build_cold_rc=$rc build_cold_ms=$(ms "$s" "$e")"
  [ "$rc" -eq 0 ] || exit "$rc"
  [ -x "$IMPL/logstats" ] || { echo "missing executable logstats"; exit 4; }

  s=$(ts); ( cd "$IMPL" && bash build.sh ) > "$OUT/build-$LANG_-warm-$STAMP.log" 2>&1; rc=$?; e=$(ts)
  echo "build_warm_rc=$rc build_warm_ms=$(ms "$s" "$e")"

  s=$(ts); bash "$ROOT/harness/run_all.sh" "$IMPL/logstats" > "$OUT/tests-$LANG_-$STAMP.log" 2>&1; rc=$?; e=$(ts)
  echo "tests_rc=$rc tests_ms=$(ms "$s" "$e")"
  tail -1 "$OUT/tests-$LANG_-$STAMP.log"

  s=$(ts); bash "$ROOT/harness/perf.sh" "$IMPL/logstats" > "$OUT/perf-$LANG_-$STAMP.log" 2>&1; rc=$?; e=$(ts)
  echo "perf_rc=$rc perf_total_ms=$(ms "$s" "$e")"
  grep -E '^(perf|PASS|FAIL)' "$OUT/perf-$LANG_-$STAMP.log" | tail -2

  files=$(find "$IMPL" -type f \( -name '*.c' -o -name '*.h' -o -name '*.go' -o -name '*.rs' -o -name '*.sd' \) \
    -not -path '*/target/*' -not -path '*/.gocache/*' -not -path '*/.gopath/*' | sort)
  echo "source_files=$(echo "$files" | sed '/^$/d' | wc -l)"
  echo "source_lines=$(echo "$files" | sed '/^$/d' | xargs -r wc -l | tail -1 | awk '{print $1}')"
  echo "readme_lines=$(wc -l < "$IMPL/README.md" 2>/dev/null || echo 0)"
} | tee "$LOG"
