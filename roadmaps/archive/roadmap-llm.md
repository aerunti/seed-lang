# LLM roadmap — small seed-native decoder

Status: conditional research track · Baseline: `0.1.5-alpha` · Depends on
`roadmap-ml.md` and `seed-libs` text/JSON/file primitives.

The old LLM roadmap described a Grove `llm_*` stack with a 25M baseline,
checkpoints, mixed precision and a Portuguese corpus pipeline. That code is not
in this repository. This version reimplements the smallest end-to-end decoder:
corpus → tokenizer → dataset → forward/backward → AdamW → checkpoint →
generation → evaluation. CPU first; no Python on the path.

## Objective

Deliver a small decoder-only Transformer that can learn a real tokenizer, train
all main weights on a bounded corpus, save/load a checkpoint and generate text
deterministically. It is a proof of the complete flow, not a competitor to
production LLMs.

## Target configuration (first cut)

```text
vocab:        256-1024 (learned BPE after the fixed-vocab baseline)
context:      64-256 tokens
layers:       1-4
hidden:       64-256
heads:        2-8
mlp:          4x hidden
dtype:        f32 CPU
dataset:      a small, licensed, clean text corpus
```

## Packages

| Package | Responsibility |
|---|---|
| `tokenizer` | fixed/byte baseline then trainable BPE with serialization |
| `text_dataset` | corpus load, train/val split, blocks, input/target shift, batches |
| `llm_config` | versioned config: vocab, context, layers, dims, dtype, seed, shapes |
| `llm_decoder` | embeddings, causal attention, MLP, norms, logits |
| `llm_train` | forward, cross-entropy, backward, AdamW, gradient clipping |
| `llm_checkpoint` | config + weights + optimizer + session + tokenizer |
| `llm_infer` | greedy, top-k, top-p, temperature, context limit, seed |
| `llm_eval` | validation loss/perplexity, golden next token and generation |
| `llm_runner` | corpus manifest, audit, training loop, reports |

## Gates

### LLM0 — Oracle and contract

- Build a reference oracle (Python/nanoGPT-style or a small C harness) used
  **outside** the product path to compare logits and loss.
- Define the checkpoint/config/tokenizer contract shared by train and
  inference.
- Define numeric tolerance, seeds and the reproducibility rule.
- Establish a licensed corpus and a manifest (source, license, hash, size).

**Exit:** the same prompt/weights produce matching next-token distributions in
the oracle and a minimal Seed forward within the tolerance.

### LLM1 — Tokenizer

- Fixed/byte tokenizer first; then trainable BPE with merges, round-trip and
  serialization.
- Compression and round-trip tests per domain (English, code, Seed source).
- Unknown characters have a defined fallback; no lossy normalization without a
  record.

**Exit:** round-trip is lossless for the corpus; tokenizer files load in a fresh
process.

### LLM2 — Dataset and config

- Deterministic train/val split, fixed blocks, batching and shuffling by seed.
- Context bounds enforced; no silent truncation.
- Config serializes every shape and training constant.
- Corpus audit records file counts, tokens, dedupe and contamination checks.

**Exit:** a manifest reproduces the same batches across runs and machines.

### LLM3 — Forward and loss

- Implement embeddings, causal multi-head attention, MLP, residual and norm.
- Cross-entropy with stable log-sum-exp; mask future tokens.
- Parameter count matches the config; no hidden allocation per token beyond the
  documented workspace.

**Exit:** forward matches the oracle within tolerance; loss decreases on an
overfit batch.

### LLM4 — Backward and optimizer

- Backward for every trainable tensor; finite-difference check on a small
  parameter slice.
- Gradient clipping, overflow detection and AdamW with bias correction.
- Deterministic update for a fixed seed.

**Exit:** a tiny model overfits a batch; loss and gradient checks pass.

### LLM5 — Checkpoint and resume

- Save/load config, weights, optimizer state, step, loss history, RNG and
  tokenizer.
- Resume continues with the same next-step loss within tolerance.
- Corrupt/truncated/oversized files fail cleanly.
- Format is versioned; migration is documented.

**Exit:** save → reload → train reproduces the uninterrupted run.

### LLM6 — Inference

- Greedy, top-k, top-p and temperature; seeded sampling.
- Context limit and stop conditions; no unbounded generation.
- Greedy from a reloaded checkpoint equals full recomputation.
- A CLI can prompt and stream tokens without Python.

**Exit:** deterministic generation from a checkpoint; a 50-token run meets the
declared time/memory budget.

### LLM7 — Evaluation

- Validation loss/perplexity on a held-out split.
- Golden next-token and generation fixtures.
- Use `tests/llm/tasks/` as a task-level check of generated Seed code; a runner
  records pass/fail with the model/config.
- Publish the baseline model scores; do not compare unlike runs.

**Exit:** one command evaluates a checkpoint and writes a reproducible report.

### LLM8 — Scale and hardening

- Grow parameters only after the flow is correct and measured.
- Optional mixed precision only with a loss-scale policy and parity tests.
- Optional GPU only through `roadmap-ml.md` ML7.
- Adversarial inputs (empty, max context, invalid UTF-8) and OOM behavior.

**Exit:** the target size trains within a recorded budget; no correctness
regression against the smaller baseline.

## Non-goals

- LLaMA/GPT-class quality.
- Python in the runtime path.
- CUDA/Metal before the CPU flow closes.
- Multimodal or agent training in this roadmap.
- Claiming task quality from training loss alone.

## Risks

| Risk | Mitigation |
|---|---|
| Gradient bugs | Finite-difference and oracle comparison |
| Tokenizer drift between train/infer | One serialized artifact and round-trip tests |
| Checkpoint incompatibility | Versioned format and resume test |
| Corpus licensing/dedupe | Manifest + audit before training |
| Overfitting the eval | Hold-out split and contamination check |
| Scope grows into a product | First cut is one small decoder, one corpus |
