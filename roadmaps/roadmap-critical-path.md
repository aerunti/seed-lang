# Critical path across the Seed AI roadmaps

Status: coordination document · Baseline: `0.1.5-alpha` · Scope: only the
optional AI tracks (`roadmap-ml.md`, `roadmap-llm.md`, `roadmap-llm-25m.md`,
`roadmap-distill-llm.md`, `roadmap-inference.md`, `roadmap-seed-harness.md`).

This is not a product commitment. It exists so the AI tracks share contracts
instead of inventing incompatible formats. None of it blocks a Seed release.

## 1. Role of each track

| Track | Role | Output |
|---|---|---|
| `roadmap-ml.md` | numeric base | owner-safe CPU tensors, kernels, tiny graph |
| `roadmap-llm.md` | native training stack | tokenizer, decoder, optimizer, checkpoint, generation |
| `roadmap-llm-25m.md` | sovereign small model | `tiny25m-seed-v1` trainable/inferable |
| `roadmap-distill-llm.md` | data factory and students | `dataset-v1`, Student A/B GGUFs |
| `roadmap-inference.md` | native serving | `seed-infer serve` on `:11434` |
| `roadmap-seed-harness.md` | agent loop | `harness` N1–N4 using any engine |

## 2. Contracts to freeze at M0

### IF-1 — One model artifact

- safetensors + tokenizer BPE + `config.json`; one naming/version scheme.
- Producers: `roadmap-llm.md` and `roadmap-llm-25m.md`.
- Consumers: `roadmap-inference.md` loader; distillation exports use the same
  card metadata even when the file is GGUF.
- No track invents its own format; conversion lives in `model_io`.
- Version examples: `tiny25m-seed-v1`, `student-a-g1650-v1`; the card embeds
  the dataset hash.

### IF-2 — Serving API

- OpenAI-compatible subset (`POST /v1/chat/completions`, plus
  `/v1/completions`) on port `11434`.
- Implementations: Ollama today, `seed-infer serve` later.
- Consumers: harness `--engine ollama|seed`; switching engine must not change
  the harness.
- Equivalence test: the same prompt/tool suite against both engines, with
  structurally valid responses.

### IF-3 — Tool and action contract

- Tools: `calc`, `sql`, `bash`, `websearch`, `browser`, `seed_check`.
- Actions: `ANSWER`, `SEARCH(tool)`, `ASK`, `PROPOSE(demand)`.
- Defined by `roadmap-llm-25m.md`; executed by the harness through isolated
  processes; students are trained on the same format.
- A tool call outside the schema is a failure, not free text.

### IF-4 — Objective verifier

- `seed check` and `seed test` are the deterministic arbiter for Seed code.
- Used by distillation (data filter), the 25M model (best-of-N) and the harness
  (stop condition).
- No LLM judge in the training/stop loop.

### IF-5 — Versioned corpus and dataset

- The curated `.sd` corpus produces `corpus-v1` with a manifest.
- Distillation and the 25M Seed level consume the same tag; no second corpus.
- Eval tasks are hashed and excluded before any training.

### IF-6 — Development cycle (proposal)

```text
observe -> hypothesize -> plan -> implement -> test -> verify -> learn
```

- The teacher documents cycles; the student learns one step at a time.
- Verified successes and documented failures are both data.
- The harness owns the state machine; the model makes semantic judgments.

## 3. Dependency chain

```text
M0 contracts
  ├─ A: harness H0–H2 with Ollama
  ├─ B: corpus -> dataset -> students
  └─ C: 25M levels 1→3 -> artifact v1
             └─ inference INF0–INF2
  └────────────────────────────────────► M5 integration
```

The longest chain is `M0 -> corpus -> 25M level 3 -> artifact -> inference ->
harness`. Branches A and B run in parallel; the harness does not wait for the
native model, and distillation does not wait for the 25M.

## 4. Milestones

| Milestone | Content | Objective criterion | Depends |
|---|---|---|---|
| M0 Contracts | IF-1..IF-6 written; schema repo; model card template | Five documents reviewed and linked | none |
| M1 Harness | H1+H2 with Ollama | N2 closes a real Seed issue and `seed test` passes | M0 |
| M2 Data | corpus-v1 + dataset-v1 or 25M levels 1–2 | ≥30k verified examples, or level 2 metrics met | M0 |
| M3 Model | 25M levels 2–3 | abstention ≥80%, false refusal ≤10%, Seed validity target | M0 (+ corpus) |
| M4 Inference | INF0+INF1+INF2 | `seed-infer serve` answers the equivalence suite with `tiny25m-seed-v1`, no Python | M3 |
| M5 Integration | harness `--engine seed` | N2 with the native model, tools and verifier | M1+M3+M4 |

## 5. Coexistence rules

1. **Bridge before sovereignty:** Ollama keeps every track usable while
   `seed-infer` does not exist.
2. **One format, many consumers:** GGUF/Q4 are conversions of the canonical
   artifact, not independent exports.
3. **Verifier as common language:** quality debates end in `seed check`/
   `seed test` results.
4. **Numeric parity is a prerequisite:** the native stack replaces the oracle
   only after the parity gate.
5. **Joint versioning:** a release cites `{artifact, corpus-hash,
   tool-spec-version}` so all sides are reproducible.
6. **No release coupling:** an AI failure never redefines the language or a
   platform support claim.

## 6. Interface risks

| # | Risk | Mitigation |
|---|---|---|
| C1 | Contract drift between tracks | M0 freeze; changes need cross-track review |
| C2 | Tokenizer differs between training and inference | Same BPE files in the artifact; equivalence test |
| C3 | `seed` and Ollama behave differently with tools/streaming | IF-2 suite before any default switch |
| C4 | Two corpora with different filters | IF-5 single tag and versioned scripts |
| C5 | Students miss the tool contract | Distillation includes tool-call data |
| C6 | Harness hides compiler failures | IF-4 real verifier; no LLM judge |
| C7 | Native inference diverges numerically | Greedy parity from INF1 |
| C8 | Scope consumes core capacity | This document is conditional; core roadmap wins |

## 7. What would cancel a track

- No consumer after a documented pilot.
- A contract that cannot be met without changing the language in a way the
  core rejects.
- Model quality below the recorded threshold after the agreed budget.
- A platform or library dependency that cannot be supported under the current
  target matrix.

Cancellation is a valid outcome; it is recorded, not hidden.
