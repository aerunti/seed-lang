#!/bin/sh
# beginner_session.sh — one command that sets up a beginner session, and one that
# summarises it. The protocol is docs/START_HERE.md; this script removes the
# friction that made the session a queue of manual steps.
#
#   sh tools/beginner_session.sh new DIR      # set up DIR and install the toolchain
#   sh tools/beginner_session.sh report DIR   # medians per task from DIR/session.csv
#
# `new` writes:
#   DIR/tasks.txt       the ten prompts, to be read verbatim
#   DIR/session.csv     the record sheet of §4, header only
#   DIR/transcript.log  where the participant's terminal transcript goes
#   DIR/prefix/         an installed toolchain (seed in prefix/bin)
#   DIR/README.txt      what the facilitator does, in order
#
# It needs only what the project already requires: cc, sh, coreutils, awk. No Python,
# no network.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

cmd="${1:-}"
case "$cmd" in
  new)    DIR="${2:-}" ;;
  report) DIR="${2:-}" ;;
  *) echo "usage: beginner_session.sh new|report DIR" >&2; exit 2 ;;
esac
[ -n "$DIR" ] || { echo "beginner_session: DIR is required" >&2; exit 2; }

if [ "$cmd" = "new" ]; then
  mkdir -p "$DIR" || exit 1
  if [ -e "$DIR/session.csv" ]; then
    echo "beginner_session: $DIR already has a session.csv; use a fresh directory" >&2
    exit 1
  fi

  cat >"$DIR/tasks.txt" <<'EOF'
Seed beginner session — read each prompt verbatim, do not add hints.

1. Write a program that prints `hello world`.
2. Read two numbers and print their sum.
3. Read a number and print whether it is even or odd.
4. Print the multiplication table from 1 to 10 for a number you read.
5. Compute the factorial of a number, both iteratively and recursively.
6. Print the first N Fibonacci numbers.
7. Compute the average of a list of numbers.
8. Count the vowels in a text file.
9. Model a student with a name and grades, then compute the class average.
10. Read a file, count its lines, and write the count to another file.
EOF

  cat >"$DIR/session.csv" <<'EOF'
participant,task,completed,time_mmss,runs,error1,error2,error3,positioned,help_events,concepts,loc,no_magic,output_matches
EOF

  : >"$DIR/transcript.log"

  cat >"$DIR/README.txt" <<'EOF'
Beginner session — facilitator sheet (introductory reference: docs/START_HERE.md)

Before the participant arrives
  1. Run: make -C bootstrap seed0
          ./bootstrap/seed0 tools/seed/seed_install.sd -- PREFIX
     (PREFIX = the directory above)
     then check: PREFIX/bin/seed --version  (or compile the hello example once)
  2. Read docs/START_HERE.md once.
  3. Have tasks.txt open; the CSV is for after each task.

During the session
  - The facilitator does not explain the language. If asked, read the error message
    aloud; count it as one help event.
  - Start the timer at the participant's first command (the "time to first program"
    number is task 1's time).
  - Stop rule: 20 minutes with no progress on one task; write the blocker and move on.
  - After each task, ask the "no magic" question and write the answer verbatim.

Filling session.csv
  participant   P1/P2/P3
  task          1-10
  completed     yes/no
  time_mmss     mm:ss
  runs          number of compile+run attempts before the first correct output
  error1..3     the first three error messages, verbatim
  positioned    yes/no/partially (does the message name a line/column/symbol)
  help_events   integer
  concepts      the concepts the participant used, comma separated
  loc           non-empty, non-comment lines in the final program
  no_magic      the answer, verbatim (quote it if it has commas)
  output_matches yes/no

Afterwards
  Run: sh tools/beginner_session.sh report DIR
  Keep the summary with the session data. Update ROADMAP only when the evidence
  changes priorities.
EOF

  echo "beginner_session: installing the toolchain into $DIR/prefix"
  [ -x "$ROOT/bootstrap/seed0" ] \
    || make -C "$ROOT/bootstrap" seed0 >>"$DIR/install.log" 2>&1
  if ! "$ROOT/bootstrap/seed0" "$ROOT/tools/seed/seed_install.sd" -- \
      "$DIR/prefix" >>"$DIR/install.log" 2>&1; then
    echo "beginner_session: FAIL — the install failed (see $DIR/install.log)" >&2
    tail -20 "$DIR/install.log" >&2
    exit 1
  fi
  if [ ! -x "$DIR/prefix/bin/seed" ]; then
    echo "beginner_session: FAIL — no seed wrapper in $DIR/prefix/bin" >&2
    exit 1
  fi
  cat >"$DIR/hello.sd" <<'EOF'
fn main() {
  print("hello world");
}
EOF
  if ! "$DIR/prefix/bin/seed" "$DIR/hello.sd" -o "$DIR/hello" >"$DIR/hello.out" 2>&1; then
    echo "beginner_session: FAIL — the installed compiler cannot build hello" >&2
    sed 's/^/  /' "$DIR/hello.out" >&2
    exit 1
  fi
  echo "beginner_session: ok — $DIR is ready ($DIR/README.txt, tasks.txt, session.csv)"
  exit 0
fi

# ---- report -------------------------------------------------------------
CSV="$DIR/session.csv"
[ -f "$CSV" ] || { echo "beginner_session: no $CSV" >&2; exit 1; }
rows=$(($(wc -l <"$CSV") - 1))
if [ "$rows" -le 0 ]; then
  echo "beginner_session: $CSV has no rows yet" >&2
  exit 1
fi
echo "== per task (n = rows with a time)"
awk -F, '
  NR == 1 { next }
  {
    t = $4; gsub(/[^0-9]/, "", t)
    if ($4 ~ /^[0-9]+:[0-9][0-9]$/) {
      split($4, p, ":")
      sec = p[1] * 60 + p[2]
    } else sec = -1
    n[$2]++
    if (sec >= 0) { k[$2]++; s[$2] += sec; v[$2, k[$2]] = sec }
    if ($5 != "" && $5 ~ /^[0-9]+$/) { u[$2]++; w[$2, u[$2]] = $5 + 0 }
    if ($3 == "yes") ok[$2]++
    if ($10 != "" && $10 ~ /^[0-9]+$/) h[$2] += $10
  }
  END {
    printf "%-4s %6s %7s %9s %8s %8s\n", "task", "rows", "done", "median_s", "runs", "help"
    for (t = 1; t <= 10; t++) {
      if (n[t] == 0) continue
      m = 0
      if (k[t] > 0) {
        # insertion sort, no external sort
        for (i = 2; i <= k[t]; i++) {
          x = v[t, i]; j = i - 1
          while (j >= 1 && v[t, j] > x) { v[t, j + 1] = v[t, j]; j-- }
          v[t, j + 1] = x
        }
        m = v[t, int((k[t] + 1) / 2)]
      }
      mr = 0
      if (u[t] > 0) {
        for (i = 2; i <= u[t]; i++) {
          x = w[t, i]; j = i - 1
          while (j >= 1 && w[t, j] > x) { w[t, j + 1] = w[t, j]; j-- }
          w[t, j + 1] = x
        }
        mr = w[t, int((u[t] + 1) / 2)]
      }
      printf "%-4d %6d %7d %9d %8d %8d\n", t, n[t], ok[t] + 0, m, mr, h[t] + 0
    }
  }' "$CSV"
echo "== session summary: runs to first correct output, concepts used, and time to first program"
echo "   keep this report with the session data; update ROADMAP when the evidence changes priorities."
