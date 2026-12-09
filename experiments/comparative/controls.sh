#!/usr/bin/env bash
# Negative controls for the comparative gate.
#
# A benchmark that cannot fail is a print statement. Each control breaks one
# part of the evidence and requires `report.sh --strict` to say FAIL, then
# requires the untouched evidence to say ok. If a corruption slips through, the
# gate is not testing what it claims to test.
#
#   1. oracle          - reference.sh must reproduce published values
#   2. mutated sources - a mutant must disagree with the oracle
#   3. corrupted evidence - wrong answer, SKIP, samples that do not repeat,
#                            a missing row: each must make the gate say FAIL
#   6. the bound       - one hiccup must NOT change the verdict
#   7. the engine      - bytes that are foreign, that moved, or that no file
#                        names at all
#   8. engine digest   - an edit and a rename alone must move the stamp
#   9. runner contract - stdin arrives, RSS is the child's, timeout is 124,
#                        a binary that cannot exec is 127
#  10. sizes and prose - parity_n under n; --write twice makes one file and
#                        never touches the text outside the markers
#
# 3 has a partner, 6: the same row with one 2x sample must *not* change the
# verdict. A gate that refuses every row passes the corruptions just as easily
# as a gate that refuses the unsound ones.
set -u
export LC_ALL=C

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
HERE="$ROOT/experiments/comparative"
RESULTS="$HERE/scratch/results.json"
TMP="$HERE/scratch/controls"

while [ $# -gt 0 ]; do
  case "$1" in
    --results) RESULTS="$2"; shift ;;
    *) echo "controls: unknown option: $1" >&2; exit 2 ;;
  esac
  shift
done

. "$HERE/measure.sh"   # for engine_digest only; nothing here runs a benchmark

# The document region report.sh splices; keep in step with its BEGIN/END.
BEGIN_MARKER='<!-- comparative:begin -->'
END_MARKER='<!-- comparative:end -->'

status=0
fail() { echo "control FAIL: $1"; status=1; }
ok() { echo "control ok: $1"; }

rm -rf "$TMP"
mkdir -p "$TMP"

if [ ! -f "$RESULTS" ]; then
  echo "controls FAIL: no evidence to corrupt ($RESULTS)"
  exit 1
fi

# ---------------------------------------------------------------- 1. oracle
if bash "$HERE/reference.sh" --selftest >/dev/null; then
  ok "oracle reproduces published values"
else
  fail "oracle does not reproduce published values"
fi

# ------------------------------------------------------- 2. mutated sources
# The point is not that a mutant is wrong - it is that this harness notices.
N=2000
CC="${CC:-cc}"
want="$(bash "$HERE/reference.sh" sum "$N" | tr -d '\n')"

for variant in orig mutant; do
  source="$HERE/corpus/sum/c/sum.c"
  [ "$variant" = mutant ] && {
    source="$TMP/sum_mutant.c"
    cp "$HERE/corpus/sum/c/sum.c" "$source"
    sed -i 's/total += i;/total += 1;/' "$source"
  }
  "$CC" -O2 "$source" -o "$TMP/sum_$variant" || fail "sum_$variant did not build"
done

got_orig="$(echo "$N" | "$TMP/sum_orig" | tr -d '\n')"
got_mut="$(echo "$N" | "$TMP/sum_mutant" | tr -d '\n')"
if [ "$got_orig" != "$want" ]; then
  fail "the unmutated C program does not match the oracle ($got_orig != $want)"
elif [ "$got_mut" = "$want" ]; then
  fail "the oracle accepted a mutated C program ($got_mut)"
else
  ok "mutated C program disagrees with the oracle ($got_mut), original matches"
fi

# The very compiler the rows were measured with, resolved by the same code:
# one idea of where seedc comes from, and it is the one that can be traced to
# compiler/seedc.sd.
NATIVE="$(bash "$HERE/measure.sh" --seedc 2>/dev/null)" || NATIVE=""
if [ -n "$NATIVE" ] && [ -x "$NATIVE" ]; then
  cp "$HERE/corpus/sum/seed/sum.sd" "$TMP/sum_mutant.sd"
  sed -i 's/total = total + i + (i + 1) + (i + 2) + (i + 3);/total = total + 1;/' "$TMP/sum_mutant.sd"
  if "$NATIVE" "$TMP/sum_mutant.sd" "$TMP/sum_mutant_seed" &&
     chmod +x "$TMP/sum_mutant_seed"; then
    got="$(echo "$N" | "$TMP/sum_mutant_seed" | tr -d '\n')"
    if [ "$got" = "$want" ]; then
      fail "the oracle accepted a mutated seed-core program ($got)"
    else
      ok "mutated seed-core program disagrees with the oracle ($got != $want)"
    fi
  else
    fail "seedc did not build the mutated seed-core program"
  fi
else
  echo "control not executed: no traceable native compiler, seed-core mutant skipped"
  status=1
fi

# --------------------------------------------------- 3. corrupted evidence
corrupt() {
  jq -c --arg kind "$1" '
    (.rows | to_entries
       | map(select(.value.status == "ok" and .value.role == "perf"))
       | .[0].key) as $i |
    if $i == null then error("no healthy perf row to corrupt; the control proves nothing")
    else . end |
    if $kind == "wrong-output" then
      .rows[$i].output = (if .rows[$i].expected == "1\n" then "2\n" else "1\n" end)
    elif $kind == "skip" then
      .rows[$i] |= (.status = "SKIP" | .detail = "control: toolchain withheld")
    elif $kind == "bimodal" then
      # Half the samples sit away from the centre: the row does not repeat, and
      # publishing a median over it is describing an instrument, not a program.
      # The spread rules watch rows at or above the floor (2 ms); a quick-run
      # row below it is scaled into that regime first, unchanged in shape -
      # the findings turn on ratios, and a row whose samples disagree about
      # its centre is unsound at any scale.
      (.rows[$i].median_ms) as $c0 |
      (if $c0 >= 2.0 then 1.0 else 4.0 / $c0 end) as $k |
      ($c0 * $k) as $c |
      .rows[$i].median_ms = $c | .rows[$i].samples_ms = [$c, $c, $c * 1.6, $c * 1.6, $c * 1.6]
    elif $kind == "outlier" then
      # Tight, then a sample four times the centre. The median absolute deviation
      # cannot see this, so the ceiling has to; it is the only thing between a
      # hiccup and a run that measured something else entirely. Scaled like the
      # bimodal row above, for the same reason.
      (.rows[$i].median_ms) as $c0 |
      (if $c0 >= 2.0 then 1.0 else 4.0 / $c0 end) as $k |
      ($c0 * $k) as $c |
      .rows[$i].median_ms = $c | .rows[$i].samples_ms = [$c, $c, $c, $c, $c * 4]
    elif $kind == "hiccup" then
      # What this host actually does to a 13 ms program: one sample twice the
      # others, four samples agreeing. Expected to stay acceptable. Kept at the
      # scale the row already has, on purpose: this control asks that the
      # verdict not move, and it must not move whether or not the spread rules
      # watch. (No apostrophes anywhere in this comment: it sits inside a
      # single-quoted jq program the shell must not re-parse.)
      .rows[$i].median_ms as $c | .rows[$i].samples_ms = [$c, $c, $c, $c, $c * 2.1]
    elif $kind == "missing-row" then
      .rows = [ .rows | to_entries[] | select(.key != $i) | .value ]
    elif $kind == "foreign-engine" then
      # Sound rows, measured by an engine that is not the one checked out. The
      # commit is the same on both sides of an edit to a dirty worktree, so
      # nothing else in the file can say this.
      .engine = "0000000000000000"
    elif $kind == "moved-engine" then
      # The run itself watched the engine change: two programs made these samples.
      .engine_moved = true
    elif $kind == "no-engine" then
      del(.engine)
    else
      error("no corruption named \($kind)")
    end' "$RESULTS" > "$TMP/$1.json"
}

for kind in wrong-output skip bimodal outlier missing-row foreign-engine moved-engine; do
  if ! corrupt "$kind"; then
    fail "$kind could not be prepared"
    continue
  fi
  if bash "$HERE/report.sh" --results "$TMP/$kind.json" --strict \
       >/dev/null 2>"$TMP/$kind.err"; then
    fail "strict gate accepted a $kind results file"
  else
    if grep -q "$kind" "$TMP/$kind.err" ||
       grep -qiE 'output|SKIP|sample|ceiling|missing|engine' "$TMP/$kind.err"; then
      ok "$kind rejected by the strict gate"
    else
      fail "$kind rejected, but not for the stated reason:"
      sed 's/^/      /' "$TMP/$kind.err" | head -5
    fi
  fi
done

# --------------------------------------------------- 6. the bound is not a
# blanket refusal: one preempted sample must leave the verdict where it was.
if corrupt hiccup; then
  bash "$HERE/report.sh" --results "$RESULTS" --strict >/dev/null 2>&1
  untouched=$?
  bash "$HERE/report.sh" --results "$TMP/hiccup.json" --strict >/dev/null 2>&1
  hiccuped=$?
  if [ "$untouched" = "$hiccuped" ]; then
    ok "one 2x sample does not change the verdict"
  else
    fail "a single preempted sample changed the verdict ($untouched -> $hiccuped):"
    bash "$HERE/report.sh" --results "$TMP/hiccup.json" --strict 2>&1 >/dev/null | head -3
  fi
else
  fail "the hiccup control could not be prepared"
fi

if bash "$HERE/report.sh" --results "$RESULTS" --strict >/dev/null 2>&1; then
  ok "untouched evidence passes the strict gate"
else
  fail "untouched evidence does not pass the strict gate (see the report run)"
fi

# ------------------------------------- 7. evidence that cannot name its engine
# Strict *reading* of unstamped evidence stays a note - those numbers exist and
# saying so is honest. Writing it into the record is the thing that must be
# refused, because the document is read as a description of the code next to it.
if corrupt no-engine; then
  printf '# Bench\n\n%s\n\nold evidence\n\n%s\n' "$BEGIN_MARKER" "$END_MARKER" \
    > "$TMP/doc.md"
  if bash "$HERE/report.sh" --results "$TMP/no-engine.json" \
       --write "$TMP/doc.md" >"$TMP/no-engine.out" 2>"$TMP/no-engine.err"; then
    fail "unstamped evidence was written into the record"
  elif grep -q "no engine stamp" "$TMP/no-engine.err" \
       && grep -q "old evidence" "$TMP/doc.md"; then
    ok "evidence naming no engine is kept out of the record"
  else
    fail "unstamped evidence refused, but not as stated:"
    sed 's/^/      /' "$TMP/no-engine.err" | head -3
  fi
else
  fail "the no-engine control could not be prepared"
fi

# ------------------------------------------------ 8. the digest is sensitive
# The stamp must name the chain, not decorate the file: the same bytes under a
# new name are a different engine, and one edited byte is too. Fake roots, so
# this control does not wait for a nine-minute bootstrap.
mkroot() { # dir  — a minimal tree engine_digest accepts
  mkdir -p "$1/bootstrap" "$1/compiler" "$1/tools/seed"
  printf 'A' > "$1/bootstrap/aaa.c"
  printf 'B' > "$1/bootstrap/bbb.c"
  printf 'H' > "$1/bootstrap/h.h"
  printf 'M' > "$1/bootstrap/Makefile"
  printf 'S' > "$1/compiler/seedc.sd"
  printf 'T' > "$1/tools/seed/seedbuild.sd"
}
rm -rf "$TMP/engine_a" "$TMP/engine_b" "$TMP/engine_c" "$TMP/engine_d"
mkroot "$TMP/engine_a"
d_a=$(engine_digest "$TMP/engine_a")
cp -a "$TMP/engine_a" "$TMP/engine_d"
mkroot "$TMP/engine_b"
mv "$TMP/engine_b/bootstrap/aaa.c" "$TMP/engine_b/bootstrap/zzz.c"
d_b=$(engine_digest "$TMP/engine_b")
mkroot "$TMP/engine_c"
printf 'A2' >> "$TMP/engine_c/bootstrap/aaa.c"
d_c=$(engine_digest "$TMP/engine_c")
d_a2=$(engine_digest "$TMP/engine_a")
if [ "$d_a" != "$d_b" ] && [ "$d_a" != "$d_c" ] && [ "$d_a" = "$d_a2" ] \
   && [ "$d_a" = "$(engine_digest "$TMP/engine_d")" ]; then
  ok "engine digest: rename and edit move it, unchanged bytes reproduce it"
else
  fail "engine digest is not sensitive as claimed (a=$d_a rename=$d_b edit=$d_c)"
fi
# and the stamp this tree earns is the one the harness measures with: the
# default root and an explicit naming of it must agree.
if [ "$(engine_digest)" = "$(engine_digest "$ROOT")" ]; then
  ok "engine digest: the default root and the named tree agree on the engine"
else
  fail "engine digest: the default root and '$ROOT' disagree"
fi

# ---------------------------------------------------- 9. the runner contract
# report.sh trusts runner.c for the numbers; here the contract that trust rests
# on is checked directly: stdin arrives, RSS is the child's, a timeout reports
# 124, a binary that cannot exec reports 127.
if "$CC" -O2 -Wall -Wextra "$HERE/runner.c" -o "$TMP/runner" 2>"$TMP/runner_build.err"; then
  rep="$TMP/rep"; out="$TMP/out"; errf="$TMP/err"
  "$TMP/runner" 5 "$rep" "$out" "$errf" -- "$TMP/definitely_not_here" > /dev/null 2>&1
  if grep -qx 'exit=127' "$rep"; then
    ok "runner: a binary that cannot exec is reported as 127"
  else
    fail "runner: missing binary did not report exit=127 ($(tr '\n' ' ' < "$rep"))"
  fi
  "$TMP/runner" 1 "$rep" "$out" "$errf" -- "$(command -v sleep)" 30 > /dev/null 2>&1
  if grep -qx 'exit=124' "$rep" && grep -qx 'timeout=1' "$rep"; then
    ok "runner: an expired child reports timeout and exit 124"
  else
    fail "runner: timeout did not report exit=124/timeout=1 ($(tr '\n' ' ' < "$rep"))"
  fi
  printf '42\n' | "$TMP/runner" 5 "$rep" "$out" "$errf" -- \
    /bin/sh -c 'read v; printf "%s\n" "$v"' > /dev/null 2>&1
  if [ "$(cat "$out")" = "42" ]; then
    ok "runner: stdin reaches the child"
  else
    fail "runner: stdin did not reach the child (got '$(cat "$out")')"
  fi
  "$TMP/runner" 5 "$rep" "$out" "$errf" -- /bin/true > /dev/null 2>&1
  if awk -F= '$1=="rss_kb" {exit !($2 > 0)}' "$rep"; then
    ok "runner: peak RSS of the child is reported nonzero"
  else
    fail "runner: rss_kb missing or zero ($(tr '\n' ' ' < "$rep"))"
  fi
else
  fail "runner.c did not build for the contract control"
fi

# --------------------------------------------- 10. sizes and the written prose
if jq -e --arg q "$(jq -r '.quick' "$RESULTS")" '
     all(.sizes[]; if $q == "true" then .n == .parity_n
         else .n > .parity_n end)' "$RESULTS" > /dev/null; then
  ok "sizes: n sits above parity_n (full) or on it (quick)"
else
  fail "sizes: parity_n is not below n for every workload"
fi

# The prose outside the markers is the document; the splice must not touch it,
# and writing the same evidence twice must make one file, not drift.
strip_between() {
  awk -v b="$BEGIN_MARKER" -v e="$END_MARKER" '
    $0 == b {inside = 1; next} $0 == e {inside = 0; next}
    !inside' "$1"
}
DOC_ORIG="$ROOT/docs/BENCHMARKS.md"
if [ ! -f "$DOC_ORIG" ]; then
  echo "control not executed: no tracked document to splice"
else
  cp "$DOC_ORIG" "$TMP/doc2.md"
  cp "$DOC_ORIG" "$TMP/doc3.md"
  if ! bash "$HERE/report.sh" --results "$RESULTS" --write "$TMP/doc2.md" \
       > /dev/null 2>&1; then
    fail "--write of clean evidence into the document copy was refused"
  else
    if bash "$HERE/report.sh" --results "$RESULTS" --write "$TMP/doc3.md" \
         > /dev/null 2>&1 && cmp -s "$TMP/doc2.md" "$TMP/doc3.md"; then
      ok "writing the record twice from one evidence makes one file"
    else
      fail "the second --write changed the document (or refused to run)"
    fi
    if diff <(strip_between "$DOC_ORIG") <(strip_between "$TMP/doc2.md") \
         >/dev/null; then
      ok "the record keeps the text outside the markers intact"
    else
      fail "--write changed text outside the markers:"
      diff <(strip_between "$DOC_ORIG") <(strip_between "$TMP/doc2.md") | head -6
    fi
  fi
fi

exit "$status"
