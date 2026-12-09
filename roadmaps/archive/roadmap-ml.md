# ML roadmap — CPU-first numeric base

Status: conditional research track · Baseline: `0.1.5-alpha` · Depends on
`seed-libs` (new packages), the `f32`/`f64` ABI and `spawn`.

The old ML roadmap assumed a large Grove corpus (`tensor_cpu`, `tensor_cuda`,
`graph_runtime`, ONNX, multimodal models). None of that exists in `seed-lang`,
and it is not carried over. This version reimplements the smallest useful base:
owner-safe CPU tensors, kernels, a tiny graph/transformer, checkpointing and a
reproducible benchmark. Accelerators are optional and later.

## Objective

Prove a seed-native numeric/ML vertical:

```text
tensor -> kernels -> nn/loss/optim -> model_io
       -> graph runtime -> tiny transformer -> CPU training/inference
```

No Python on the critical path. Python may generate fixtures or an oracle, but
it is not a runtime dependency.

## Current baseline

- `f32`/`f64` arithmetic and ABI are tested; arrays, buffers, `List` and `Map`
  exist.
- `tests/llm/tasks/` contains 16 prompt/ref programs; `tests/llm_refs.sh` is
  the reference checker for LLM-generated Seed. It is an evaluation asset, not
  a training stack.
- No tensor package, no autograd, no optimizer, no checkpoint format.
- `spawn`/`parallel for` provide structured CPU concurrency.
- `seed-libs/crypto` proves the pattern of a Seed implementation with optional
  target intrinsics and a portable fallback.

## Packages

| Package | Responsibility | First cut |
|---|---|---|
| `tensor` | owned contiguous `f32` 1D/2D, shape, stride, bounds | yes |
| `tensor_cpu` | add/mul/matmul, transpose, elementwise, reductions | yes |
| `nn` | dense, activation, softmax, layer norm/RMS norm | yes |
| `loss` | MSE, cross-entropy, numerical stability | yes |
| `optim` | SGD, Adam/AdamW, state | yes |
| `model_io` | versioned checkpoint read/write, hashes | yes |
| `graph_runtime` | small static graph; optional ONNX subset later | after core |
| `transformer` | attention/block/decoder fixture | after core |
| `tensor_gpu` | optional accelerator behind a device contract | much later |

Packages live in `seed-libs` only if general-purpose; otherwise a separate
experimental repository with its own consumers.

## Gates

### ML0 — Contract and baseline

- Freeze tensor layout (row-major, shape, stride, ownership), error model
  (shape/bounds/allocation) and the numeric policy (`f32` first, tolerance).
- Define the checkpoint/version contract and the dependency on `f64`/`f32`.
- Establish a benchmark harness with host, compiler version, shapes and
  tolerances.
- Explicitly exclude automatic differentiation, CUDA, ONNX and multimodal work
  until the CPU vertical passes.

**Exit:** reviewed contract; a baseline `matmul` benchmark command exists.

### ML1 — Owner-safe tensor

- Create/drop, view/slice under the call-scoped view rules, copy and reshape.
- Bounds-checked access; no hidden global allocator.
- Deterministic cleanup; `mem_live` returns to baseline after a test.
- Tests for shape mismatch, zero size, overflow and aliasing.

**Exit:** the tensor tests pass in debug and optimized builds; no leak.

### ML2 — CPU kernels

- Add/mul/scale, matmul (naive then blocked), transpose, reductions.
- Define accumulation order and tolerance; a result must be reproducible for
  the same build.
- Optional `spawn` parallelism only with disjoint writes and a measured gain.
- Compare against a small C reference outside the critical path.

**Exit:** numeric tests pass within tolerance; a benchmark record exists.

### ML3 — NN, loss and optimizer

- Dense layer, ReLU/sigmoid/softmax, layer/RMS norm.
- MSE and cross-entropy with stable log-sum-exp.
- SGD and Adam/AdamW with explicit state ownership.
- A tiny XOR or linear-regression training example converges.

**Exit:** the example trains to a target loss; checkpoint/reload reproduces the
result.

### ML4 — Model I/O and reproducibility

- Versioned checkpoint with config, tensors, optimizer state, seed and hash.
- Reload produces the same next-step predictions for the same seed.
- Corrupt/truncated/oversized files fail cleanly.
- No Python required to read or write.

**Exit:** round-trip and corruption tests pass; the format is documented.

### ML5 — Graph runtime and tiny transformer

- Small static graph (nodes, inputs, outputs) with a CPU executor.
- Attention/block/decoder built from the primitives; parameter count matches
  the config.
- Forward pass on a fixed corpus; loss decreases with training.
- Optional ONNX subset only with a real consumer.

**Exit:** a tiny decoder trains and generates deterministically from a reloaded
checkpoint.

### ML6 — Evaluation and fixtures

- Use `tests/llm/tasks/` as one evaluation corpus: prompt in, program out,
  checked by `seed check`/`seed run`.
- A runner records pass/fail, seed and model config.
- Separate training loss from task quality; do not claim one from the other.

**Exit:** one command evaluates a checkpoint on the fixed task set.

### ML7 — Optional accelerator

Only after ML1–ML5 are green.

- One device contract (device, dtype, copy, sync, errors).
- One backend (CUDA or Metal), not both, driven by an actual host.
- CPU remains the reference; GPU results are compared within tolerance.
- No accelerator dependency in the core package.

**Exit:** a recorded speedup on a named GPU with matching results; unsupported
devices fall back or refuse.

## Non-goals

- PyTorch/TensorFlow parity.
- Automatic differentiation in the first cut.
- CUDA/Metal before the CPU vertical.
- Multimodal models and 100M+ training.
- Python as a runtime dependency.
- A GPU claim from a compile-only or simulated test.

## Risks

| Risk | Mitigation |
|---|---|
| Numeric bugs hide in floats | Fixed seeds, tolerances, independent reference |
| Tensor ownership leaks | Owner tests and `mem_live` after every suite |
| Parallel matmul races | Disjoint writes only; compare sequential/parallel |
| Scope grows into a framework | ML0 subset; one graph, one decoder |
| Accelerator work distracts | ML7 is gated on CPU closure |
| Benchmark claims are irreproducible | Record host, compiler, shapes and raw data |
