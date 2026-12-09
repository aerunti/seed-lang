# Seed harness roadmap — minimal local agent loops

Status: conditional · Baseline: `0.1.5-alpha` · Depends on `seed-libs/cli`,
`http`, `json`, `fs`, `text`, and an external model (`ollama` or
`roadmap-inference.md`).

The old harness plan used Grove `web_core`, `process`, `tree-sitter` and a
web GUI. This version reimplements a smaller harness in current Seed. It keeps
the core ideas that matter for a 4k–16k local model: surgical context, repo maps,
search/replace diffs, small prompts, isolated tool calls and an explicit stop
condition.

## Thesis

A large repository is not a large prompt. The harness wins by sending the
right signature, snippet or error at the right time, and by making the model's
work verifiable. The harness never hides a core compiler failure.

## Loop contract

| Level | User provides | Harness does |
|---|---|---|
| N1 turn | one instruction | one tool call, then answer |
| N2 goal | a stopping condition | loop until the condition passes or a limit is hit |
| N3 schedule | an interval/trigger | run the N2 loop on a timer |
| N4 proactive | a system prompt | decide what/when to work on, with strong limits |

MVP: N1 + N2. N3 is a local scheduler wrapper; N4 is experimental and disabled
by default.

## Architecture

```text
browser/terminal UI
  -> harness daemon (HTTP/JSON, seed-libs/http)
     -> model client (ollama | seed-infer)
     -> worktree sandbox (git worktree if available, else temp copy)
     -> tool executor (command, fs, seed check/test)
     -> repo map / context index
     -> diff applier (SEARCH/REPLACE)
```

State is an explicit value: level, goal, trigger, system prompt, linear
history, step/cost/time limits. No closures; tool handlers are named IDs.

## Gates

### H0 — Contract and safety

- Freeze the config format, message schema, tool schema, diff format and exit
  codes.
- One model endpoint contract (`ollama` or `seed-infer`); switching engine
  requires no harness change.
- Define sandbox boundaries: one worktree/temp copy per run, no parent shell
  state, no secret in prompts/logs.
- Define the stop condition and hard limits (steps, wall time, cost, output
  size).
- Define the failure rule: a failed tool call is data, not a crash; a failed
  gate stops the loop.

**Exit:** the contract is documented; a fake model drives the state machine
without network.

### H1 — N1 turn and tools

- `harness turn "..."` sends one prompt with a bounded repo map and executes
  one tool call.
- Tools: read/write file, list, search, run command, `seed check`, `seed test`.
- Commands run without a persistent shell; stdout/stderr are captured and
  truncated.
- The model can request a diff; the harness applies it only after a dry run.

**Exit:** a turn edits a file in a temp worktree and the change survives; a
failed command is reported back.

### H2 — N2 goal loop

- `harness goal --until "seed test passes" --prompt "fix X"`.
- Each iteration gets a fresh, bounded context: repo map, changed files, last
  error, task list.
- The loop stops on the condition, step/time/cost limit or repeated no-progress.
- History is append-only; progress is written to a file so a restart can
  continue.
- The harness never marks success without running the verifier.

**Exit:** a real issue in a small repo is fixed with a 4k-context local model;
the log shows the verifier passing.

### H3 — Context engineering

- Repo map of signatures (function/struct/enum/const) bounded to ~1.5k tokens;
  fallback to grep when no parser/index exists.
- Search/replace diff editing; the model never re-emits whole files.
- Local context retrieval (keyword or simple index) returns a few snippets.
- Micro-prompts for read-error, make-patch, run-test; each fits the context
  window.
- Decontaminate the repo map from secrets and generated artifacts.

**Exit:** a 50-file repo produces a map under budget; a patch under 500 tokens
applies; retrieval returns relevant lines.

### H4 — N3 schedule and N4 proactive

- N3: run the N2 loop on an interval or external trigger; record each run;
  prevent overlapping runs.
- N4: a system prompt plus a watcher may choose work, but every action is still
  bounded and logged; disabled by default.
- Worktree isolation and cleanup on cancellation.
- No automatic push or merge; a human reviews the diff.

**Exit:** a scheduled run completes and is cancellable; N4 cannot exceed its
limits.

### H5 — GUI, hardening and packaging

- A minimal local UI (terminal or web) for chat/goal/schedule, logs and stop.
- No auth on localhost in the first cut; bind loopback only.
- Malformed model output, tool failure, timeout, huge output and interrupted
  patch are tested.
- Package `harness` with the Seed toolchain; document model setup.
- Measure the local loop latency and context size.

**Exit:** the harness runs a real N2 task end to end with Ollama and with
`seed-infer` when available; limits are in the docs.

## Non-goals

- A cloud multi-tenant service.
- Training a model (see the LLM roadmaps).
- Replacing `seed check`/`seed test` with an LLM judge.
- Persistent shell state or arbitrary unsandboxed commands.
- Automatic merge/push without review.
- A full IDE.

## Risks

| Risk | Mitigation |
|---|---|
| Weak model loops forever | Hard limits, no-progress detection, verifier stop |
| Context still too large | Repo map + diffs + retrieval, measured token budget |
| Destructive tool calls | Temp worktree, dry-run patch, no auto-push |
| Harness hides a compiler bug | Surface the real error; do not special-case it |
| Engine drift | One endpoint contract and an equivalence suite |
| GUI distracts from core | N1/N2 first; UI last |
