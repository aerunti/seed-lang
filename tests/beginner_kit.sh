#!/bin/sh
# beginner_kit.sh — the session kit works before a human sits down with it.
#
# The beginner baseline (ROADMAP queue item 6) needs three people; what a machine can
# check is that the *kit* is ready: one command installs the toolchain into a fresh
# directory, the prompts and the record sheet are written, the installed compiler
# builds the first program, and the report reads a filled CSV back with the median
# time and runs per task. Without this, the session fails on setup instead of on the
# language, and the numbers would be about the facilitator.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "beginner-kit: setting up a session directory"
if ! sh "$ROOT/tools/beginner_session.sh" new "$TMP/s1" >"$TMP/new.log" 2>&1; then
  echo "beginner-kit: FAIL — the kit could not set up a session" >&2
  sed 's/^/  /' "$TMP/new.log" >&2
  exit 1
fi
for f in tasks.txt session.csv README.txt transcript.log prefix/bin/seed; do
  if [ ! -e "$TMP/s1/$f" ]; then
    echo "beginner-kit: FAIL — the kit did not create $f" >&2
    exit 1
  fi
done
if [ "$(grep -c '^[0-9]' "$TMP/s1/tasks.txt")" -ne 10 ]; then
  echo "beginner-kit: FAIL — tasks.txt does not have the ten prompts" >&2
  exit 1
fi
printf 'fn main() {\n  print("hello world");\n}\n' >"$TMP/s1/first.sd"
if ! "$TMP/s1/prefix/bin/seed" "$TMP/s1/first.sd" -o "$TMP/s1/first" >"$TMP/s1/first.out" 2>&1; then
  echo "beginner-kit: FAIL — the installed compiler did not build the first program" >&2
  sed 's/^/  /' "$TMP/s1/first.out" >&2
  exit 1
fi
chmod +x "$TMP/s1/first"
got="$("$TMP/s1/first" 2>&1)"
if [ "$got" != "hello world" ]; then
  echo "beginner-kit: FAIL — the first program printed [$got]" >&2
  exit 1
fi
echo "beginner-kit: one command installs, writes the sheet and builds hello"

# the setup must refuse to overwrite a session in progress (the rows are evidence)
if sh "$ROOT/tools/beginner_session.sh" new "$TMP/s1" >"$TMP/twice.log" 2>&1; then
  echo "beginner-kit: FAIL — a second setup overwrote an existing session" >&2
  exit 1
fi
echo "beginner-kit: a session directory is not overwritten"

# ---- the report, on a known CSV -----------------------------------------
cat >"$TMP/s1/session.csv" <<'EOF'
participant,task,completed,time_mmss,runs,error1,error2,error3,positioned,help_events,concepts,loc,no_magic,output_matches
P1,1,yes,4:30,2,,,,yes,0,print,3,,"yes"
P1,2,yes,9:10,3,"expected ';'",,,yes,1,argv,8,,"yes"
P2,1,yes,7:00,1,,,,yes,0,print,3,,"yes"
P2,2,no,20:00,5,"unknown variable",,,no,2,-,6,,"no"
EOF
out="$(sh "$ROOT/tools/beginner_session.sh" report "$TMP/s1" 2>&1)"; rc=$?
if [ "$rc" -ne 0 ]; then
  echo "beginner-kit: FAIL — report exited $rc" >&2
  printf '%s\n' "$out" >&2
  exit 1
fi
# task 1: times 270 and 420 -> median 270; task 2: 550 and 1200 -> median 550
line1="$(printf '%s\n' "$out" | awk '$1 == "1" && $2 == 2 { print $4, $5 }')"
line2="$(printf '%s\n' "$out" | awk '$1 == "2" && $2 == 2 { print $4, $5 }')"
if [ "$line1" != "270 1" ]; then
  echo "beginner-kit: FAIL — task 1 medians: got [$line1] want [270 1]" >&2
  printf '%s\n' "$out" >&2
  exit 1
fi
if [ "$line2" != "550 3" ]; then
  echo "beginner-kit: FAIL — task 2 medians: got [$line2] want [550 3]" >&2
  printf '%s\n' "$out" >&2
  exit 1
fi
echo "beginner-kit: the report gives median time and runs per task"

# an empty sheet is not a result
printf 'participant,task,completed,time_mmss,runs,error1,error2,error3,positioned,help_events,concepts,loc,no_magic,output_matches\n' >"$TMP/s1/session.csv"
if sh "$ROOT/tools/beginner_session.sh" report "$TMP/s1" >"$TMP/empty.log" 2>&1; then
  echo "beginner-kit: FAIL — the report accepted a sheet with no rows" >&2
  exit 1
fi
echo "beginner-kit: control — an empty sheet is refused, not reported as zero"

echo "beginner-kit: ok (setup, ten prompts, hello, no overwrite, medians, empty-sheet control)"
