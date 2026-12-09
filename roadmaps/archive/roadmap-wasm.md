# WebAssembly roadmap

Status: planned · Baseline: `0.1.5-alpha` · Depends on a new backend and image
writer; the current compiler is self-hosted and emits native images directly.

The old WASM roadmap assumed an LLVM backend and proposed `wasm32-*` as new LLVM
targets. The current compiler does not use LLVM, so this version has a harder
starting point: WebAssembly requires a real backend, a runtime and a capability
model. It is a candidate target, not a promised one.

## Decision

Implement WebAssembly as a **compiler-owned backend** for a named subset, not as
a second language compiler:

```text
source -> parser/checker -> LIR -> wasm32 backend -> .wasm writer
```

An external `clang`/`wasm-ld` escape hatch may be used for experiments, but it
is not the product path and cannot be cited as Seed support. A target is
supported only when compiler, runtime, libraries, runner and a consumer pass.

## Target profiles

| Target | Purpose | First cut |
|---|---|---|
| `wasm32-unknown-unknown` | pure modules, plugins, host imports | yes |
| `wasm32-wasi` | CLI-style sandboxed tools | after core |
| `wasm32-browser` | convenience profile over unknown-unknown | later |
| `wasm32-component` | WASI Preview 2 / component model | later |

## Gates

### W0 — Contract and inventory

- Freeze the subset: integers, floats, bools, structs, arrays, strings/bytes
  (runtime-backed), pure functions and explicit exports.
- Decide pointer width: wasm32 pointers are 32-bit; no `u64` pointer aliasing.
- Define host imports/exports, memory ownership and trap behavior.
- Define capability classes and the compile-time refusal model.
- Inventory what `seed-libs` is pure enough to compile unchanged.

**Exit:** reviewed contract; no backend code.

### W1 — Backend and writer minimal

- LIR lowering for the core subset; 32-bit pointer layout.
- Emit a valid `.wasm` module with types, functions, memory, exports and data.
- A pure `add(i32,i32)->i32` export is callable from a host.
- Bounds/traps are explicit; no fake libc.

**Exit:** a Node/Wasmtime smoke calls the export with the expected result.

### W2 — Core runtime

- Bump allocator, strings, `bytes`, copy/compare, formatting needed by
  `print` where the profile permits.
- Bounds/assert/panic trap.
- Memory export policy and ownership documented.
- No threads, files or network in unknown-unknown unless imported.

**Exit:** string interpolation, arrays and structs run in a host; traps are
tested.

### W3 — WASI profile

- WASI imports for stdout/stderr, args, env, files, clock and random where
  available.
- `main` command-style programs run under Wasmtime/Wazero.
- Unsupported services (`sockets`, `spawn`, `mmap`, raw syscall) are refused at
  check time, not link time.
- Runner integration: `seed run --target wasm32-wasi` only when a runner is
  configured.

**Exit:** a Seed CLI prints, reads args, reads/writes a sandbox file and exits
with a code.

### W4 — Host imports/exports and browser

- Explicit export names; numeric ABI first.
- Memory convention for strings/bytes: host allocates/writes/passes
  pointer+length; Seed returns pointer+length through a documented helper.
- `seed_alloc`/`seed_free`/`seed_bytes_len` helpers where needed.
- Browser/Node example; no DOM API hidden as native Seed.

**Exit:** a browser page calls a Seed function with a string and receives a
string; ownership is documented and tested.

### W5 — Library subset and capability gating

- Classify `seed-libs` packages: portable, adaptable, refused.
- Start with pure packages (`text`, `json` if stable, base64/hash-style
  packages) and grow only with a consumer.
- Target-aware checker/codegen diagnostics for unavailable builtins.
- Package manifests can declare the WASM platform; no silent fallback.

**Exit:** at least 5 pure packages compile and run a smoke under a host; the
compatibility table is published.

### W6 — Artifacts, tooling and hardening

- `seed build --target wasm32-*` writes the artifact and a manifest with
  target, toolchain, exports, runner and limits.
- `seed test` for the WASM target when a runner is configured.
- Malformed input, memory growth, trap and import failure tests.
- Performance/size record against a native baseline; regressions recorded.

**Exit:** one consumer ships a WASM artifact; docs list the subset and the
unrun items.

## Capability matrix (initial)

| Capability | unknown-unknown | WASI | native |
|---|---|---|---|
| math/strings/bytes | yes | yes | yes |
| alloc/copy/compare | yes | yes | yes |
| print | host import | yes | yes |
| args/env | no | yes | yes |
| file I/O | no | yes | yes |
| time/random | import or no | yes | yes |
| network | no | no initially | yes |
| process/fork | no | no | yes |
| threads/spawn | no | no initially | yes |
| raw syscall/MMIO | no | no | Linux/bare only |

## Non-goals

- Browser DOM/CSS/Web APIs as if they were Seed.
- Emscripten as the first target.
- Full WASI Preview 2 in the first cut.
- Exporting `string`/`bytes` directly without a memory convention.
- A compiler-only WASM claim.
- Assuming native pointer size or native syscalls.

## Risks

| Risk | Mitigation |
|---|---|
| New backend cost exceeds value | Named subset, one profile, host smoke first |
| Pointer-width bugs | wasm32 layout audit; no u64 pointer alias |
| Runtime scope explodes | Core subset first; WASI after |
| Libraries claim compatibility falsely | Capability gating and published matrix |
| External toolchain becomes the real path | Experiments labelled; product path is compiler-owned |
| Browser expectations exceed reality | Explicit host-import contract, no fake DOM |
