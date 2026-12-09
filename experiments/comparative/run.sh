#!/usr/bin/env bash
# Comparative benchmarks: the same problem, measured across implementations.
#
#   bash experiments/comparative/run.sh                  baseline record
#   bash experiments/comparative/run.sh --strict         the same, as a gate
#   bash experiments/comparative/run.sh --quick          reduced sizes
#   bash experiments/comparative/run.sh --samples 9 --only sieve
#   bash experiments/comparative/run.sh --tier micro|core|all   select the bench tier (default core)
#   bash experiments/comparative/run.sh --write-doc      rewrite the tables in the tracked document
#   COMPARATIVE_MAX_LOAD=4 ...                           allow a busier host (default 2.0)
#
# Order matters. The oracle is checked before anything is measured; measure.sh
# builds and verifies every target before timing it; the negative controls
# prove the gate can fail; report.sh renders and judges. A missing toolchain is
# a SKIP: recorded in the baseline, refused in strict.
#
# The tables in the tracked document change only with --write-doc, and only
# for a full, unfiltered run: a --quick or --only run measures a narrow subset
# and would otherwise replace the recorded baseline with numbers that do not
# describe it.
set -u

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
HERE="$ROOT/experiments/comparative"
DOC="$ROOT/docs/BENCHMARKS.md"
RESULTS="${COMPARATIVE_RESULTS:-$HERE/scratch/results.json}"
STRICT=""
NARROW=""
WRITE_DOC=""
TIER=core
MEASURE=()

while [ $# -gt 0 ]; do
  case "$1" in
    --strict) STRICT="--strict" ;;
    --write-doc) WRITE_DOC=1 ;;
    --quick) MEASURE+=("--quick"); NARROW=1 ;;
    --samples)
      MEASURE+=("$1"); shift
      while [ $# -gt 0 ] && [ "${1#--}" = "$1" ]; do MEASURE+=("$1"); shift; done
      continue ;;
    --only)
      MEASURE+=("$1"); NARROW=1
      shift
      while [ $# -gt 0 ] && [ "${1#--}" = "$1" ]; do MEASURE+=("$1"); shift; done
      continue ;;
    --tier)
      [ $# -ge 2 ] || { echo "comparative: --tier needs a value" >&2; exit 2; }
      TIER="$2"; MEASURE+=("--tier" "$2"); shift ;;
    *) echo "comparative: unknown option: $1" >&2; exit 2 ;;
  esac
  shift
done

cd "$ROOT" || exit 2

if [ -n "$NARROW" ] && [ -n "$WRITE_DOC" ]; then
  echo "comparative: FAIL - --write-doc needs a full, unfiltered run" >&2
  exit 1
fi
if [ -n "$WRITE_DOC" ] && [ "$TIER" != core ]; then
  echo "comparative: FAIL - --write-doc writes the core table; run without --tier" >&2
  exit 1
fi

# The native row builds its own compiler: measure.sh asks tools/seed/seedbuild.sd for
# the artifact its cache key derives from compiler/seedc.sd. Nothing here
# decides where a seedc lives, because a binary found in a cache directory is
# not evidence about the compiler this tree contains (docs/BENCHMARKS.md).

# A busy host turns a 10% median-spread bound into 0.13-0.31 and the strict gate goes
# red on findings that are not about the code (2026-11-15: a rapidocr job on 10 of 24
# cores, 14 spread findings, no config change). Refuse to record while the machine is
# loaded, so a noisy run is a visible refusal instead of a plausible number.
MAX_LOAD="${COMPARATIVE_MAX_LOAD:-2.0}"
LOAD="$(cut -d' ' -f1 /proc/loadavg 2>/dev/null || echo 0)"
if awk -v l="$LOAD" -v m="$MAX_LOAD" 'BEGIN { exit !(l + 0 > m + 0) }'; then
  if [ -n "$WRITE_DOC" ] || [ -n "$STRICT" ]; then
    echo "comparative: FAIL - load average ${LOAD} is above ${MAX_LOAD}:" \
         "the samples would be too noisy to gate on or to record." \
         "Wait for the host, or set COMPARATIVE_MAX_LOAD." >&2
    exit 1
  fi
  echo "comparative: warning: load average ${LOAD} is above ${MAX_LOAD}:" \
       "read this run as indicative; it is not recorded" >&2
fi

echo "comparative: checking the oracle"
bash "$HERE/reference.sh" --selftest || {
  echo "comparative: FAIL - reference.sh does not reproduce published values" >&2
  exit 1
}

echo "comparative: measuring"
bash "$HERE/measure.sh" --out "$RESULTS" "${MEASURE[@]}" || {
  echo "comparative: FAIL - measurement did not complete" >&2
  exit 1
}

echo "comparative: negative controls"
bash "$HERE/controls.sh" --results "$RESULTS" || {
  echo "comparative: FAIL - the gate does not react to broken evidence" >&2
  exit 1
}

echo "comparative: reporting"
if [ -n "$WRITE_DOC" ]; then
  bash "$HERE/report.sh" --results "$RESULTS" --write "$DOC" $STRICT
else
  if [ -n "$NARROW" ]; then
    echo "comparative: note: this run is narrowed; the tables in $DOC stay as" \
         "the recorded baseline" >&2
  fi
  bash "$HERE/report.sh" --results "$RESULTS" $STRICT
fi
