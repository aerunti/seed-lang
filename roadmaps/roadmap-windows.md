# Native Windows roadmap

Status: supported subset (beta) · Baseline: `0.1.8-alpha` · Consumers: Sprout GUI backend, `seed-libs` Windows gates.

This roadmap covers the compiler/runtime/library platform layer. The native GUI
backend promotion is tracked as `roadmap-gui-native.md` UI2; this file does not
specify widgets.

## Current baseline

Windows x86-64 emits PE/COFF and runs a supported subset. GUI evidence exists
in Sprout's Win32/RichEdit backend and its pure-Seed `gui_gates.sd` runner
(`windows-gui`, `windows-process`, `windows-lsp`, `windows-ssh`, `windows-ai`
and `windows-workbench`). ARM64, signing and full library parity remain open.

## Gates

### W0 — Preserve the working path

- Record the current build/command workflow and the exact library test set that
  passes; freeze it before changing platform code.

**Exit:** documented baseline with an executed command and its result.

### W1 — Workflow parity

- Build, install, run and test through the documented PowerShell workflow;
  paths, case and symlink behavior covered.

**Exit:** the same commands pass from a clean checkout.

### W2 — Library parity

- Run `seed-libs` gates on Windows; list skips with reasons, never as passes.

**Exit:** a recorded pass/skip table on `windows-x86-64`.

### W3 — Concurrency and terminal

- Process, pipe, thread and ConPTY behavior; clean teardown on cancellation.

**Exit:** deterministic terminal and process tests pass.

### W4 — Native GUI boundary

- Keep OS calls behind `gui_platform`; promote Sprout's backend without changing
  its observable behavior (see UI2).

**Exit:** `tests/gui_gates.sd windows-gui` passes against the packaged API.

### W5 — Packaging and signing

- Portable directory or MSIX, version metadata, icon, upgrade and uninstall.
  Signing stays explicit; no in-app update before integrity and consent exist.

**Exit:** repeatable install/upgrade/uninstall acceptance.

### W6 — ARM64 (conditional)

- Start only after a named consumer and a cross-toolchain baseline exist.

**Exit:** a declared ARM64 vertical slice passes; no general claim from an object.

## Non-goals

- Rewriting the workbench UI or its command model.
- GTK/Qt/WinUI as the application component model.
- Declaring full Windows support from a single smoke test.

## Risks

| Risk | Mitigation |
|---|---|
| Path and symlink differences | Tests run on Windows, not only cross-compiled |
| Toolchain mixing | Frozen baseline in W0 |
| Skip counts read as support | Explicit pass/skip evidence |
