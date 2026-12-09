# Inference engine roadmap — `seed-infer`

Status: conditional research track · Baseline: `0.1.5-alpha` · Depends on
`roadmap-ml.md`, `roadmap-llm.md` and `seed-libs/http`/`net`/`json`.

The old inference plan mirrored a Rust `mentat` engine and assumed Grove
`tensor`/`tokenizer`/`web_core`. This version reimplements the minimum
sovereign path in current Seed: load a model, tokenize, run the decoder with a
KV cache, and serve an OpenAI-compatible endpoint without Python or
`llama.cpp` in the product path.

## Thesis

The harness should be able to switch `--engine ollama` to `--engine seed`
without changing its interface. Everything the engine needs — tokenizer,
weights, forward pass, sampling, HTTP — is Seed. Ollama remains the bridge
until this engine passes the equivalence suite.

## Architecture

```text
prompt -> tokenizer -> decoder (RMSNorm, attention, MLP, KV cache)
       -> sampler (greedy/top-k/top-p)
       -> detokenizer -> HTTP OpenAI-compatible response
```

| Layer | Seed package |
|---|---|
| model loader | `model_io` (safetensors/GGUF subset) |
| tokenizer | `tokenizer` (BPE artifact) |
| tensor/kernels | `tensor`, `tensor_cpu`, optional `tensor_gpu` |
| decoder | `llm_decoder` + `llm_infer` |
| server | `seed-libs/http` + `json` |
| CLI | `seed-libs/cli` |

## Gates

### INF0 — Format and loader

- Freeze the canonical artifact: safetensors + tokenizer + config, plus an
  optional GGUF import path for existing models.
- mmap/read the file; validate header, shapes, dtype and bounds before use.
- F16/BF16 to F32 conversion where required; no silent precision claim.
- `inspect` lists tensors and metadata; corrupt/truncated files fail cleanly.

**Exit:** a tiny checkpoint and a 7B Q4 import both inspect and load on Linux;
memory is bounded by the mapping.

### INF1 — CPU inference

- BPE tokenizer, decoder forward, KV cache and sampling.
- Greedy output matches the training implementation on the same checkpoint.
- Context and memory limits are explicit; no unbounded allocation.
- A 25M model generates 50 tokens within the recorded budget on CPU.

**Exit:** deterministic greedy generation from a reloaded checkpoint; a 7B Q4
model loads without OOM on the reference machine.

### INF2 — HTTP OpenAI compatibility

- `seed-infer serve --port 11434` with `POST /v1/completions` and
  `/v1/chat/completions`.
- Bounded request/response sizes, timeouts, streaming or a documented
  non-streaming first cut.
- Error shape is compatible; no hidden Python.
- Same prompt suite passes against Ollama and `seed-infer` structurally.

**Exit:** `curl` and the harness both complete a request; the equivalence suite
has a recorded result.

### INF3 — Quantization and performance

- Q4/Q8 path for the decoder, or a documented reason to stay F32/F16.
- Measure tokens/s, memory and load time against the CPU baseline.
- Correctness check against the unquantized model within tolerance.
- No GPU requirement for the first cut.

**Exit:** the 7B Q4 target fits the declared memory and meets the throughput
needed by the harness.

### INF4 — Harness integration

- `harness --engine seed` selects the local endpoint; no harness code changes
  beyond configuration.
- Tool calls and stop conditions work through the same contract as Ollama.
- Failure/timeout fallback is explicit; no silent switch of engine.
- `seed.toml` or `harness.toml` records the engine and model.

**Exit:** a goal loop runs with `--engine seed` and closes a real Seed task;
the same loop runs with Ollama.

### INF5 — Hardening and packaging

- Malformed model, OOM, long prompt, cancellation and concurrent requests.
- Install/package `seed-infer` as a normal Seed binary.
- Versioned model card and compatibility matrix with the harness.
- Document the supported model architectures; refuse others by name.

**Exit:** the release installs and serves on Linux; limitations are published.

## Non-goals

- Competing with `llama.cpp` on every architecture.
- Training in the engine (that is `roadmap-llm.md`).
- CUDA/Metal in the first cut.
- A model registry or downloader in the compiler.
- Claiming OpenAI compatibility beyond the documented endpoints.
- Python in the product path.

## Risks

| Risk | Mitigation |
|---|---|
| Model format drift | Canonical artifact + explicit GGUF import and validation |
| Numeric divergence | Greedy parity against training implementation |
| 7B memory too high | mmap, quantisation, measured budgets |
| HTTP compatibility gaps | One prompt suite against both engines |
| Scope becomes a serving platform | One model family, one endpoint, one consumer |
| No fallback when engine fails | Explicit error; Ollama remains the bridge |
