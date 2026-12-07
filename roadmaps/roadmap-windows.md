# Windows x86-64 roadmap — current variant

Status: active, supported subset (beta) · Baseline: `0.1.5-alpha` · Target:
Windows x86-64, PowerShell 7 only.

The old Windows roadmap planned a native LLVM/CMake/MinGW host port and a Grove
matrix. The current repository already builds and runs `seedc.exe` natively,
emits PE/COFF executables and DLLs, ships a PowerShell build/install path and
packs an Inno Setup installer. The remaining work is parity and hardening, not
a first port.

## Current baseline

- `tools/seed/seedbuild.sd`, `tools/seed/seed_windows_corpus.sd` and
  `seed-libs/run-tests-windows.sd` are the supported path.
- PE console and GUI executables; DLLs with export directory, VERSIONINFO and
  assembly manifest; per-user/all-users installer; `seed pack`.
- PowerShell gate: 124 successful cases, 1 expected refusal, 0 gaps, 0
  breaks, 0 skips at the last recorded run.
- `seed-libs`: 21 of 30 packages supported on Windows (partial adapters).
- Content-addressed store and `kind = "lib"` project packaging remain
  Linux-only; Windows stages local dependency trees directly.
- No Cygwin, MSYS2, Git Bash or GNU make requirement.

## What is not replanned

| Old item | Reason |
|---|---|
| First native `seed.exe` and CMake/Ninja build | Already done through the C bootstrap and Seed compiler. |
| LLVM/LLD/MinGW toolchain driver | Not the current architecture; MinGW is only an optional C fixture/toolchain input. |
| COFF object/link/archive parity as a first milestone | The compiler owns the PE writer; no external linker for Seed-only code. |
| Grove Windows inventory | Replaced by the `seed-libs` platform matrix. |
| Wine as evidence | Native Windows is required; Wine is not a substitute. |

## Gates

### W0 — Preserve the supported path

- PowerShell 7 is the only shell contract; no POSIX utility requirement.
- `seed.exe`, `seed0.exe`, the `seed` wrapper and installed project commands
  work from a path containing spaces and non-ASCII characters.
- The gate keeps the 1 expected refusal and adds no silent skip.
- Release artifact and `seed --version` agree.

**Exit:** `tests/gates.ps1` and a clean-VM install/run/uninstall pass.

### W1 — Project workflow parity

Today the Windows project tool validates the lock and stages local trees but
does not use the content-addressed store. Bring the user-visible workflow to
parity without inventing a registry.

- `seed new/init/check/build/run/test/pkg resolve/install/verify` behave the
  same as Linux for local path dependencies.
- Lock hashes, invalid manifest errors, missing imports and repeat builds
  match the Linux contract.
- `kind = "lib"` projects publish `libNAME-MAJOR.dll` with the same version
  identity and `seed pack` manifest.
- Document and test the deliberate Windows differences.

**Exit:** the same fixture project produces the same user-visible result on
both targets; differences are listed in `docs/WINDOWS_SUPPORT.md`.

### W2 — Library parity

The library matrix is 21/30. Close the gaps only where a real consumer needs
them.

- Port the `io` event loop, `sync`/`channel`/`task` backends and the HTTP/static
  file path to native Windows primitives (`WSAPoll`, IOCP or a documented
  equivalent, Win32 file APIs).
- Keep one portable API per package; a Linux errno, syscall number or `epoll`
  bit must not leak into the language surface.
- Every supported package has a Windows test and a platform note.

**Exit:** the named consumer set passes on Windows; packages that remain
unsupported fail with a clear platform refusal.

### W3 — Concurrency and terminal

- Verify `spawn`, `parallel for`, task marks and join semantics under the
  Windows runtime.
- Provide a terminal/PTY-compatible session API only if a TUI consumer needs
  it; otherwise document the refusal.
- Keep console UTF-8 output, Ctrl+C handling and exit codes explicit.

**Exit:** task/concurrency tests pass natively; terminal behavior is either
supported and tested or refused by name.

### W4 — Packaging, signing and store

- Keep `seed pack` as the payload/ZIP/installer path.
- Extend `seed pkg` store/install to Windows, or document the staged-tree
  behavior as the supported contract.
- Production Authenticode is a release dependency; the self-signed gate stays
  as the pipeline test.
- Side-by-side major versions, tamper refusal and uninstall stay covered.

**Exit:** a release job packs, signs, installs, runs, verifies and uninstalls
from a clean VM; `release.json` records hashes and signer state.

### W5 — Windows ARM64 (conditional)

Not planned until the ARM64 backend exists. When it does:

- ABI, PE relocations, exception/unwind policy, runtime services and library
  adapters are one vertical slice.
- Tests run on real ARM64 Windows or a documented VM; cross-compilation alone
  is not support.

**Exit:** compiler, runtime, named libraries, install and a consumer pass.

### W6 — Hardening

- Fault injection for child-process pipes, file replacement, DLL search path,
  descriptor exhaustion and antivirus-style sharing violations.
- Long paths, UNC paths, reserved names, case-insensitive collisions and
  read-only files.
- Measure gate wall time and keep it bounded.

**Exit:** the failure matrix is deterministic; no test depends on a developer
machine state.

## Non-goals

- Full Linux parity for raw syscalls, `epoll`, `/proc` or `fork`.
- A POSIX compatibility layer as the supported runtime.
- Claiming Windows support from Wine or cross-compilation.
- Replacing the PowerShell path with an MSYS2/Git Bash requirement.

## Risks

| Risk | Mitigation |
|---|---|
| Two project workflows diverge | Shared fixtures and user-visible contract in W1 |
| Library adapters leak Linux assumptions | Portable API + platform refusal + per-package test |
| Signing blocks release | Keep self-signed gate; production certificate is a tracked dependency |
| Windows-only failures appear late | Native gate in CI, no skip without a named reason |
| ARM64 scope expands silently | W5 is conditional on the backend and a consumer |
