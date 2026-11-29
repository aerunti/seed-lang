#!/usr/bin/env bash
# LLM baseline: the ten N7a beginner tasks attempted by small models through
# OpenCode Go (https://opencode.ai/docs/console/go/).
#
# Why: human sessions need three participants the project does not have. This
# script runs the same ten tasks with the same protocol shape — a prompt, then
# the compiler's verbatim message as feedback, counting attempts until the output
# matches — with cheap models. It is the WEAKEST evidence class: a model is not a
# beginner (it has seen every language, and it never asks a human question), so
# this record cannot close N7a. It shows where a program gets stuck, cheaply and
# repeatedly.
#
#   ./tools/llm_baseline.sh                 # all models, all tasks
#   MODELS="beam-free" ./tools/llm_baseline.sh     # just one model
#   MODELS="mimo-v2.6-flash" TASKS="01_hello 10_lines" ./tools/llm_baseline.sh
#   ATTEMPTS=3 ./tools/llm_baseline.sh
#
# Output: experiments/llm/BASELINE_RESULTS.md (generated) and experiments/llm/results.json.
# Needs: curl, jq, cc. Fails closed without a key — an unrun case is never a pass.
set -u
set -o pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT" || exit 1
CC="${CC:-cc}"
ENDPOINT="${SEED_LLM_ENDPOINT:-https://opencode.ai/inference/go/openai/v1/chat/completions}"
MODELS="${MODELS:-mimo-v2.6-flash iceman-contributor-free beam-free}"
ATTEMPTS="${ATTEMPTS:-5}"
HTTP_TIMEOUT="${HTTP_TIMEOUT:-180}"
RUN_TIMEOUT="${RUN_TIMEOUT:-10}"

KEY="${SEED_LLM_KEY:-}"
if [ -z "$KEY" ] && [ -r "$HOME/opencode.txt" ]; then
  KEY="$(tr -d '\r\n ' <"$HOME/opencode.txt")"
fi
if [ -z "$KEY" ]; then
  echo "llm-baseline: FAIL — no API key (SEED_LLM_KEY or ~/opencode.txt)" >&2
  exit 1
fi

TASKS="${TASKS:-$(cd tests/llm/tasks && ls -d */ | sed 's#/$##' | sort)}"
if [ -z "$TASKS" ]; then
  echo "llm-baseline: FAIL — no tasks under tests/llm/tasks" >&2
  exit 1
fi

TMP="$(mktemp -d)" || exit 1
trap 'rm -rf "$TMP"' EXIT

# ---- the compiler under test: the cold chain, as every other gate builds it ----
echo "llm-baseline: building the compiler" >&2
if ! "$CC" -std=c11 -O2 -I bootstrap bootstrap/*.c -o "$TMP/seed0" 2>"$TMP/s0.err"; then
  echo "llm-baseline: FAIL — the stage-0 build failed" >&2
  sed 's/^/  /' "$TMP/s0.err" >&2
  exit 1
fi
if ! timeout 600 "$TMP/seed0" compiler/seedc.sd -- compiler/seedc.sd \
     "$TMP/seedc" 2>"$TMP/self.err"; then
  echo "llm-baseline: FAIL — seedc did not compile under seed0" >&2
  sed 's/^/  /' "$TMP/self.err" >&2
  exit 1
fi
chmod +x "$TMP/seedc"

# ---- the documentation a beginner has, verbatim (no hand-made cheat sheet) ----
DOCS="$TMP/docs.sd.txt"
{
  printf 'Seed language reference (docs/LANGUAGE.md, verbatim):\n\n'
  cat docs/LANGUAGE.md
  printf '\n\nA complete example program (examples/01_hello.sd):\n\n'
  cat examples/01_hello.sd
  printf '\n\nAnswer with ONE fenced code block containing only the program.\n'
} >"$DOCS"

# The sandbox holds ONLY the task's input files, so what is in it afterwards is
# what the program produced. The binary lives outside it, and so does everything
# the harness writes.
seed_sandbox() {
  local tdir=$1 dest=$2
  mkdir -p "$dest"
  for f in "$tdir"/*; do
    b=$(basename "$f")
    case "$b" in ref.sd|prompt.txt) continue;; esac
    cp "$f" "$dest/"
  done
}

# Run one program in a sandbox seeded with the task's files; print stdout and
# every file left in it, so a task that writes out.txt is compared too.
run_in_sandbox() {
  local dir=$1 bin=$2 out
  out=$( cd "$dir" || exit 1
    timeout "$RUN_TIMEOUT" "$bin" >"$TMP/run.out" 2>"$TMP/run.err"
    echo "rc=$?"
    echo "--- stdout"
    cat "$TMP/run.out"
    echo "--- files"
    for f in *; do
      echo "== $f"
      cat "$f" 2>/dev/null
    done )
  printf '%s' "$out"
}

results="$TMP/results.tsv"
: >"$results"
total=0
passed=0
if [ "${REPORT_ONLY:-0}" = 1 ]; then
  MODELS=""
fi
for model in $MODELS; do
  for task in $TASKS; do
    tdir="tests/llm/tasks/$task"
    [ -d "$tdir" ] || { echo "llm-baseline: FAIL — no task '$task'" >&2; exit 1; }
    total=$((total + 1))

    # The reference run, in its own sandbox: it defines what "correct" is.
    refdir="$TMP/$model/$task/ref"; mkdir -p "$refdir"
    cp "$tdir/ref.sd" "$refdir/ref.sd"
    if ! "$TMP/seedc" "$refdir/ref.sd" "$refdir/ref.bin" >/dev/null 2>"$TMP/ref.cc.err"; then
      echo "llm-baseline: FAIL — the reference for '$task' does not compile" >&2
      sed 's/^/  /' "$TMP/ref.cc.err" >&2
      exit 1
    fi
    chmod +x "$refdir/ref.bin"
    ref_loc=$(grep -cvE '^[[:space:]]*(//.*)?$' "$tdir/ref.sd")
    seed_sandbox "$tdir" "$refdir/run"
    expected="$(run_in_sandbox "$refdir/run" "$refdir/ref.bin")"

    # The conversation: system = the docs, user = the task, then the model's own
    # program and the compiler's verbatim answer.
    msgs="$TMP/$model-$task.json"
    jq -n --rawfile docs "$DOCS" --rawfile prompt "$tdir/prompt.txt" \
      '{messages: [{role: "system", content: $docs}, {role: "user", content: $prompt}]}' \
      >"$msgs"

    attempts=0
    status=""
    first_error=""
    : >"$TMP/errors.txt"          # one diagnostic per failed attempt, verbatim
    last_error=""
    loc=0
    code=""
    empty_tries=0
    while [ "$attempts" -lt "$ATTEMPTS" ]; do
      attempts=$((attempts + 1))
      jq --arg m "$model" '{model: $m, messages: .messages, max_tokens: 4000}' \
        "$msgs" >"$TMP/req.json"
      # A transport failure is retried a couple of times; if it persists it is
      # recorded as `api` (a failure, never a skip).
      tries=0
      while : ; do
        code_http=$(curl -s -o "$TMP/resp.json" -w '%{http_code}' --max-time "$HTTP_TIMEOUT" \
          -H "Authorization: Bearer $KEY" -H "Content-Type: application/json" \
          -H "x-opencode-session: seed-llm-baseline-${model}-${task}" \
          -H "User-Agent: seed-llm-baseline/1.0" \
          -d @"$TMP/req.json" "$ENDPOINT" 2>"$TMP/curl.err")
        [ "$code_http" = "200" ] && break
        tries=$((tries + 1))
        # A free endpoint rate-limits; back off further on 429 and keep the
        # attempt count for the record (a 429 is not the model's answer).
        if [ "$code_http" = "429" ]; then
          [ "$tries" -ge 5 ] && break
          sleep $((tries * 20))
        else
          [ "$tries" -ge 3 ] && break
          sleep 3
        fi
      done
      if [ "$code_http" != "200" ]; then
        last_error="HTTP $code_http: $(jq -r '.error.message // .error // empty' "$TMP/resp.json" 2>/dev/null | head -c 200)$(head -c 100 "$TMP/curl.err")"
        status="api"
        [ -z "$first_error" ] && first_error="$last_error"
        break
      fi
      content="$(jq -r '.choices[0].message.content // empty' "$TMP/resp.json")"
      if [ -z "$content" ]; then
        # A reasoning model can spend the whole budget before writing anything:
        # that is a transport-level miss, so retry before recording a failure.
        empty_tries=$((empty_tries + 1))
        if [ "$empty_tries" -lt 3 ]; then
          sleep 3
          continue
        fi
        last_error="empty completion (reasoning only) after $empty_tries tries"
        status="api"
        [ -z "$first_error" ] && first_error="$last_error"
        break
      fi
      # Last fenced block, or the whole answer if it is not fenced.
      # The LONGEST fenced block, not the last: a model that answers with a
      # fragment ("```\nOk(n) => ...\n```") after the program was sending the
      # fragment to the compiler.
      code="$(printf '%s\n' "$content" | awk '
        /^```/ { if (inblk) { if (length(buf) > length(best)) best = buf; buf = "" }
                 inblk = !inblk; next }
        inblk { buf = buf $0 "\n" }
        END { if (inblk && length(buf) > length(best)) best = buf; printf "%s", best }')"
      if [ -z "$code" ]; then
        code="$content"
      fi

      work="$TMP/$model/$task/a$attempts"; mkdir -p "$work"
      printf '%s' "$code" >"$work/prog.sd"
      loc=$(grep -cvE '^[[:space:]]*(//.*)?$' "$work/prog.sd")

      if ! "$TMP/seedc" --check "$work/prog.sd" >"$work/chk.out" 2>"$work/chk.err"; then
        last_error="$(head -c 400 "$work/chk.err")"
      else
        if ! "$TMP/seedc" "$work/prog.sd" "$work/prog" >"$work/cc.out" 2>"$work/cc.err"; then
          last_error="$(head -c 400 "$work/cc.err")"
        else
          chmod +x "$work/prog"
          seed_sandbox "$tdir" "$work/run"
          got="$(run_in_sandbox "$work/run" "$work/prog")"
          if [ "$got" = "$expected" ]; then
            status="ok"
            break
          fi
          last_error="output mismatch. Expected:
$expected

Got:
$got"
        fi
      fi
      [ -z "$first_error" ] && first_error="$last_error"
      printf '%s\x1f' "$(printf '%s' "$last_error" | tr '\n' ' ')" >>"$TMP/errors.txt"
      # Feedback turn: what a beginner sees, verbatim.
      jq --arg c "$content" --arg e "The Seed compiler said:
$last_error" \
        '.messages += [{role: "assistant", content: $c}, {role: "user", content: $e}]' \
        "$msgs" >"$msgs.next" && mv "$msgs.next" "$msgs"
    done
    [ -z "$status" ] && status="gave-up"
    [ "$status" = "ok" ] && passed=$((passed + 1))
    # One row per model x task: the whole point is the attempt count.
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$model" "$task" "$status" "$attempts" "$loc" \
      "$ref_loc" "$(printf '%s' "$first_error" | tr '\t\n' '  ' | cut -c1-300)" \
      "$(cat "$TMP/errors.txt")" >>"$results"
    echo "llm-baseline: $model $task -> $status after $attempts attempt(s), $loc LOC" >&2
    sleep "${PAUSE:-2}"
  done
done

# ---- records: a JSON for machines, a table for a human ----
# Rows merge into the existing record: a free endpoint rate-limits, so the run is
# often split by model, and a row from an earlier invocation must not be lost.
{
  printf '[\n'
  first=1
  while IFS=$'\t' read -r model task status tries loc refloc err chain; do
    [ "$first" = 1 ] || printf ',\n'
    first=0
    jq -nc --arg model "$model" --arg task "$task" --arg status "$status" \
      --argjson attempts "$tries" --argjson loc "$loc" --argjson ref_loc "$refloc" \
      --arg first_error "$err" --arg chain "$chain" \
      '{model: $model, task: $task, status: $status, attempts: $attempts, loc: $loc,
        ref_loc: $ref_loc, first_error: $first_error,
        errors: ($chain | split("\u001f") | map(select(length > 0)))}'
  done <"$results"
  printf '\n]\n'
} >"$TMP/new.json"

if [ -s experiments/llm/results.json ] && jq -e 'type == "array"' experiments/llm/results.json >/dev/null 2>&1; then
  # Newest row wins: the existing record comes first, so the last element of each
  # group is this run's row.
  jq -s '.[0] + .[1] | group_by([.model, .task]) | map(.[-1])
         | sort_by(.model, .task)' experiments/llm/results.json "$TMP/new.json" \
    >"$TMP/merged.json" && mv "$TMP/merged.json" experiments/llm/results.json
else
  cp "$TMP/new.json" experiments/llm/results.json
fi

{
  echo "# LLM baseline — the N7a tasks through OpenCode Go"
  echo
  echo "**Generated** by \`tools/llm_baseline.sh\` on $(date -u '+%Y-%m-%d %H:%M UTC')."
  echo "Endpoint \`$ENDPOINT\`, models: $(jq -r '[.[].model] | unique | map("`" + . + "`") | join(", ")' experiments/llm/results.json || echo \`$MODELS\`),"
  echo "$(ls -d tests/llm/tasks/*/ | wc -l) tasks, up to $ATTEMPTS attempt(s) each, docs/LANGUAGE.md as the only reference."
  echo
  echo "**Evidence class: the weakest.** A model is not a beginner: it has read"
  echo "every language, it never needs to ask a question, and it does not tire."
  echo "The record shows where a program gets stuck; it does **not** close N7a."
  echo
  echo "Rows: $(jq 'length' experiments/llm/results.json), of which \`ok\` $(jq '[.[]|select(.status=="ok")]|length' experiments/llm/results.json) and"
  echo "\`api\` (the endpoint never answered — **unrun**, not a model failure) $(jq '[.[]|select(.status=="api")]|length' experiments/llm/results.json)."
  echo
  echo "| Model | Task | Result | Attempts | LOC | Ref LOC | First message |"
  echo "|---|---|---|---|---|---|---|"
  jq -r '.[] | [.model, .task, .status, (.attempts|tostring), (.loc|tostring),
                (.ref_loc|tostring),
                (if (.errors|length) > 1 then ((.errors|length|tostring) + " messages: " + (.errors|join(" ;; ")))
                 else .first_error end | .[0:300] | gsub("\\|"; "\\|") | gsub("\n"; " "))]
         | "| `\(.[0])` | \(.[1]) | \(.[2]) | \(.[3]) | \(.[4]) | \(.[5]) | \(.[6]) |"' \
    experiments/llm/results.json
  echo
  echo "What the columns mean: *Attempts* counts compiler runs until the output"
  echo "matched the reference program in \`tests/llm/tasks/<task>/ref.sd\` (the"
  echo "human protocol's \"runs until first correct output\", goal ≤ 3); *First"
  echo "message* is the first diagnostic the model saw, verbatim and truncated."
  echo "\`api\` means the endpoint refused or returned nothing — that is a failure,"
  echo "never a skip."
} >experiments/llm/BASELINE_RESULTS.md

api_failures=$(awk -F'\t' '$3 == "api"' "$results" | wc -l)
if [ "$api_failures" -gt 0 ]; then
  echo "llm-baseline: FAIL — $api_failures task run(s) never reached the compiler (see the table)" >&2
  echo "llm-baseline: the record was still written: an unrun case is not a pass." >&2
  exit 1
fi
echo "llm-baseline: ok ($passed/$total task runs succeeded; experiments/llm/BASELINE_RESULTS.md)"
