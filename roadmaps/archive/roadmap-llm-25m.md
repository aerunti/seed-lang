# llm-25m roadmap — a small sovereign model in levels

Status: conditional research track · Baseline: `0.1.5-alpha` · Depends on
`roadmap-ml.md`, `roadmap-llm.md` and `roadmap-inference.md`.

The old 25M plan assumed a Grove training stack and a 25M checkpoint already
present. Neither is in this repository. This version reimplements the model from
zero with the current language, an external oracle for parity, and a strict rule
that only executed/verified data enters training.

## Thesis

A ~25M-parameter model is trainable on one consumer GPU and proves the whole
pipeline. It is not a reasoning model. Its job is to learn:

1. the internal language (English only; translation is external);
2. logic and **calibrated abstention** — answer, search, ask, or propose;
3. tool use and general programming;
4. the Seed domain, with compiler-checked write/verify/fix cycles.

Knowledge lives in the environment (tools, docs, databases), not in the weights.

## Target shape

| Item | Decision |
|---|---|
| Parameters | ~25M non-embedding |
| Tokenizer | learned BPE 8k–16k, tied embeddings |
| Dimensions | d=384–512, 12–16 layers, GQA, NoPE candidate |
| Context | 1024 → 2048 |
| Internal language | English only |
| Actions | `ANSWER` · `SEARCH(tool)` · `ASK` · `PROPOSE(demand)` |
| Tools | `calc`, `sql`, `bash`, `websearch`, `browser`, `seed_check` |
| Compute | one RTX 4000-class GPU for the first pass |

## Contracts

- **Model artifact:** safetensors + tokenizer + config, versioned, with a
  dataset hash and card.
- **Serving:** OpenAI-compatible `POST /v1/chat/completions` on `:11434`;
  `roadmap-inference.md` owns the server.
- **Tools:** fixed names and JSON schema; the harness executes them, not the
  model.
- **Verifier:** `seed check`/`seed test` is the objective arbiter for Seed code.
- **Corpus:** one tagged snapshot; eval benchmarks are excluded before training.
- **Cycle:** observe → hypothesize → plan → implement → test → verify → learn.
  Verified successes and documented failures both enter the dataset.

## Gates

### 25M0 — Oracle and parity plan

- Build a Python/reference training run for the chosen config.
- Define the shared checkpoint format and a logits-comparison script.
- Freeze tolerances, seeds, tokenizer version and corpus hash.
- Record the hardware and expected time.

**Exit:** the oracle trains end to end on a tiny corpus; parity procedure is
documented.

### 25M1 — Tokenizer and corpus

- Train BPE on a sample of the mixed corpus; measure compression per domain.
- Curate licensed English text, code, tool traces and Seed sources.
- Deduplicate, decontaminate eval data and record a `corpus-v1` manifest.
- Only compiler-validated Seed files enter the Seed portion.

**Exit:** tokenizer round-trip and compression targets pass; the corpus
manifest is frozen.

### 25M2 — Level 1: language

- Pretrain on English text with the chosen config.
- Evaluate held-out perplexity and paragraph generation.
- Keep the run reproducible from the manifest and seed.

**Exit:** validation loss converges; generated paragraphs are grammatical;
the run fits the recorded compute budget.

### 25M3 — Level 1.5: logic and abstention

- Synthetic, execution-filtered data: chained arithmetic, ordering, sets,
  syllogisms, cause/effect, step-by-step answers.
- 10–20% of examples require `ASK` or `SEARCH` instead of an answer.
- Train the four-action format; every example ends in one action.
- Evaluate: logic accuracy, correct abstention, false refusal, well-formed
  `PROPOSE`.

**Exit:** correct abstention ≥80%, false refusal ≤10%, proposals ≥60% with a
valid acceptance criterion.

### 25M4 — Level 2: tools and programming

- Mixture: C/Rust/Zig-like, JavaScript, Bash, SQL, HTML/CSS, replay of levels
  1–1.5.
- Tool traces: `SEARCH(sql)` → observation → `ANSWER`; `seed_check` errors →
  repair.
- Include documented development cycles (including failed hypotheses).
- Validate tool-call JSON and the action grammar.

**Exit:** pass@1 with tools is at least 2× without; valid tool calls ≥95%.

### 25M5 — Level 3: Seed domain

- Use the curated `.sd` corpus and `tests/llm/tasks/`.
- Teacher/synthetic traces: write Seed → `seed check` → read error → fix →
  verify; only verified traces and documented failures are kept.
- Borderline problems selected by current-checkpoint difficulty (p≈0.2–0.5)
  and deduplicated.
- Final mixture ~60% Seed / ~40% replay; instructions pre-translated to English.

**Exit:** syntactic validity and post-error repair meet the recorded target;
logic/abstention regression stays within limits.

### 25M6 — Translation layer (external)

- A deterministic translator (NLLB/Opus-MT or similar) between PT-BR/fr/es/it
  and English, with cache.
- Evaluate round-trip against the official translations where available.
- The model never sees non-English training text.

**Exit:** round-trip score meets the agreed threshold; latency recorded.

### 25M7 — Agent loop and best-of-N

- Harness executes actions and the cycle state machine; the model makes the
  semantic judgments.
- Best-of-8 with objective selection (`seed check`, exit code, SQL result).
- Measure gain over single-sample; cap steps/time/cost.

**Exit:** the loop completes a real Seed task; best-of-N gain is documented;
no runaway loop.

### 25M8 — Native stack

- Reproduce training and inference without Python using `roadmap-llm.md` and
  `roadmap-inference.md`.
- Logit parity against the oracle on an identical checkpoint.
- Serve the checkpoint to the harness through the inference server.

**Exit:** identical checkpoint produces the same greedy generations; the
pipeline is Python-free on the critical path.

## Optional: verifiable-reward RL

Only after 25M7 shows a stable SFT baseline. Groups N=8, reward from the
objective verifier; tool calls outside policy get zero reward; no judge LLM in
the training loop. A canary must show a gain without an abstention regression.
No online RL in production.

## Non-goals

- A general chatbot or knowledge model.
- Multilingual weights (translation is external).
- Competing with 7B+ models.
- Online learning in production.
- Including unverified synthetic code in the corpus.
- A native GPU stack before the CPU/inference path works.

## Risks

| Risk | Mitigation |
|---|---|
| 25M capacity is too low | Narrow tasks, tools, harness state machine; calibrated expectations |
| Abstention over/under-fires | Explicit false-refusal metric and rebalancing |
| Catastrophic forgetting | 30–40% replay from level 2; regression gates |
| Tool-call format breaks | Grammar-constrained decoding where available; ≥95% gate |
| Teacher data is wrong | Execution filter; only verified traces and documented failures |
| Native stack diverges | Oracle parity from gate 0 |
| Compute unavailable | Small first pass; record actual hardware/time |

## Measured results

Fill only with executed numbers:

| Metric | Target | Obtained |
|---|---|---|
| Correct abstention | ≥80% | — |
| False refusal | ≤10% | — |
| pass@1 nl2bash/sql with tools | ≥2× without | — |
| Seed syntax validity (best-of-8) | threshold | — |
| Logit parity native/oracle | 100% test tokens | — |
