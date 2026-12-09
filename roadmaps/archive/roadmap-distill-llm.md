# Seed coder distillation roadmap

Status: conditional research track · Baseline: `0.1.5-alpha` · Depends on
`roadmap-llm.md`, `roadmap-inference.md` and the current compiler as verifier.

The old distillation plan assumed a 2,425-file `.sd` corpus and a Grove ML
stack. The current repository is smaller and the compiler changed. This version
rebuilds the pipeline around the actual repo: curate the current `.sd` corpus,
validate every sample with the current compiler, generate teacher traces, and
train small students only on execution-verified data.

## Models

| Model | Base | Target | Role |
|---|---|---|---|
| Student A | Qwen2.5-Coder-1.5B-Instruct (QLoRA) | GTX 1650 4 GB | FIM/autocomplete and guided edits |
| Student B | Qwen2.5-Coder-7B-Instruct (QLoRA) | RTX 4000 20 GB / RTX 4090 24 GB | full agent loop, multi-file, tool calls |

A base without reliable tool calling is acceptable for Student A
(autocomplete-first) but not for the agent role. Verify tool calls on the base
before training.

## Hardware

| Resource | Use |
|---|---|
| RTX 4000 SFF Ada 20 GB (`gstc0`) | local teacher, validation factory, student training |
| GTX 1650 4 GB | Student A inference only; emergency QLoRA |
| RTX 4090 24 GB (optional) | faster Student B training |
| Cloud API (optional) | teacher accelerator only after a confidentiality decision |

**D0 decision:** may the language spec/corpus be sent to a third-party API?
Record `yes` or `no`; it changes generation time, not the validation rules.

## Gates

### DL0 — Decision and contracts

- Answer D0.
- Freeze the corpus schema, sample format, category tags, train/val split and
  decontamination rule.
- Define the teacher prompt pack (current `AGENTS.md`/language reference) and
  the tool-call format.
- Define what "verified" means: `seed check` for syntax/type, `seed run` for
  behavior, `seed test` for a task.

**Exit:** the contract is recorded; no data is generated before it.

### DL1 — Corpus

- Inventory current `.sd` files: `compiler/`, `examples/`, `tests/`,
  `bootstrap/` fixtures and `seed-libs` (sibling).
- Exclude negative tests, intentionally invalid fixtures, generated artifacts
  and duplicate/derived files.
- Validate each retained file with the current compiler; drop legacy syntax.
- Deduplicate exactly and approximately; tag every file with category and
  license.
- Freeze `corpus-v1` with a manifest and hashes.

**Exit:** 100% of the snapshot passes `seed check`; size and category
distribution are recorded; eval tasks are excluded.

### DL2 — Grammar and prompt pack

- Convert the current grammar (`spec/grammar.ebnf`) into a constrained-decoding
  grammar if the teacher supports it.
- Test 500 constrained samples: parse/check without manual repair.
- Document grammar gaps found; feed them back to the language repo.
- Build a system prompt with the current surface, ownership rules and common
  errors.

**Exit:** ≥95% of constrained samples parse; the grammar is versioned with the
pipeline.

### DL3 — Teacher infrastructure

- Serve a local teacher with the chosen runtime (llama.cpp/vLLM) and the
  constraint grammar.
- Measure throughput and stability for a sustained run.
- Provide a cloud fallback only if D0 allows it.
- Record the teacher identity, quantisation and context size with every
  generated sample.

**Exit:** the teacher runs stably for the recorded window and meets the
throughput needed by the pilot.

### DL4 — Pilot (GO/NO-GO)

- Select 100 tasks: 50 adapted from public benchmarks, 50 written against the
  language reference and `tests/llm/tasks/`.
- Generate candidates with the system prompt and grammar.
- Repair loop: compiler error → model → max 3 attempts.
- Validate with `seed check` and `seed run`.

**Exit:** post-repair yield ≥60% → GO; <40% → NO-GO (change teacher or use the
cloud if allowed). Record the most common errors.

### DL5 — Dataset

- Generate 30–50k examples with execution validation.
- Categories: pure functions, structs/enums + `match`, ownership/move/borrow,
  unsafe/raw, tasks/spawn, stdlib (file/net/process), bug fixing, Python→Seed,
  code explanation, structured tool calls.
- Balance difficulty with curriculum tags.
- Split 99/1 train/val; decontaminate against the eval set.
- Freeze `dataset-v1` with a manifest.

**Exit:** ≥30k verified examples; no category below 5%; every sample has a
provenance record.

### DL6 — Evaluation (HumanEval-seed)

- Port 164 HumanEval and 100 MBPP problems to Seed with executable tests.
- A parallel CPU runner computes pass@k deterministically.
- Run the untuned base models (0.5B/1.5B/3B/7B) and record the baseline.
- Add a small Seed-specific suite from `tests/llm/tasks/`.

**Exit:** one command runs the suite; the baseline table is published.

### DL7 — Students

**Student A (1.5B):**

- Choose the base for autocomplete vs agent; verify tool calls before training.
- QLoRA: LR 2e-4, cosine, 2–3 epochs, seq 2048, easy→hard curriculum.
- Export Q8_0 (~1.7 GB) and Q4_K_M (~1.05 GB).
- Gate: ≥2× base on HumanEval-seed; runs on 4 GB at ctx 8k; ≤2 pt regression
  on Python HumanEval.

**Student B (7B):**

- QLoRA on the same dataset and recipe; optional extra epoch on hard examples.
- Export Q6_K/Q8_0.
- Gate: ≥1.5× base; 32k ctx fits in 20 GB with KV headroom; ≤2 pt regression on
  Python/Rust.

Record absolute scores, not only ratios.

### DL8 — Packaging and integration

- Publish model cards: dataset hash, gate scores, quantisations, template and
  license.
- Deploy Student A (autocomplete/FIM) and Student B (agent loop) with the
  harness.
- Share one prompt pack between models and the repository's `AGENTS.md`.
- One command rebuilds both students from the dataset and corpus tags.
- Run a real coding session editing the Seed repo; record the outcome.

**Exit:** reproducible rebuild from tags; a real session works on each target;
the limitations are documented.

## Non-goals

- Training a base model from scratch (that is `roadmap-llm-25m.md`).
- Unverified synthetic data.
- Tool calling in a model that cannot emit it reliably.
- Cloud training of weights without a confidentiality decision.
- Claiming benchmark quality from a demo.

## Risks

| Risk | Mitigation |
|---|---|
| Corpus contains invalid/negative files | Gate DL1 validates every file |
| Language changes mid-project | Snapshot by version; retrain at milestones |
| 1.5B cannot model ownership semantics | Autocomplete-first framing; curriculum and grammar |
| Teacher yield is low | DL4 is an explicit GO/NO-GO |
| Catastrophic forgetting | 30–50% replay and regression gates |
| Base tool calling is broken | Test before training; choose another base |
| Dataset leaks eval tasks | Hash-based decontamination and review |
