# macOS arm64 port

**Branch:** `main` (host port; native target not started)  
**Target machine:** Mac mini, macOS 26.6.2, Apple silicon arm64, Xcode CLT 21
(Apple clang 21.0.0).  
**Source:** `seed-lang` 0.1.2-alpha, sibling `seed-libs`.

## Current status (host port only)

The host side already works on arm64:

- `make -C bootstrap seed0` builds the C11 stage-0 interpreter with clang in
  ~1 s.
- `seed0` runs `compiler/seedc.sd` on arm64 and the front end accepts
  `--check examples/01_hello.sd`.
- `seed0` can drive the compiler to emit an **x86-64 Linux ELF**:
  `file hello-x86-64` reports `ELF 64-bit LSB executable, x86-64`.
- `tools/seedbuild.sh` now uses portable `stat` helpers for macOS (`stat -f%z`,
  `stat -f%u`, `stat -f%Lp`), so its cache logic is host-portable.
- `make toolchain` completed in **22 s** on the Mac mini and produced
  `.build/seedc-cross`, an x86-64 ELF (3,492,664 bytes), while `.build/seed0` is
  a native Mach-O arm64 executable. This is the host/cross milestone, not a
  native macOS compiler.
- On Darwin, `make toolchain` builds the stage-0 interpreter and a **cross
  x86-64 `seedc`** (`.build/seedc-cross`) directly with `seed0`; it skips
  `seedc-self` because the generated compiler is an x86-64 ELF and arm64 macOS
  cannot execute it.

This is **not** a native macOS port. The language has no Mach-O arm64 emitter
yet, and the stage-0 interpreter only executes the bootstrap subset (it rejects
ordinary programs such as `print` and `for`). A produced ELF cannot run on
macOS, even under Rosetta.

## Port decision (2026-11-29)

The release path is a **dynamic Mach-O writer owned by the compiler**, not an
external clang or `ld` dependency. The writer emits `LC_LOAD_DYLINKER`,
`LC_LOAD_DYLIB` for libSystem, `LC_SYMTAB`/`LC_DYSYMTAB`, dyld bind metadata and
an ad-hoc signature. This keeps the promise that a Seed-only macOS desktop
program builds without Xcode, the same way Go's internal linker does.

A clang assembly/C bridge is allowed only as temporary M1 scaffolding to
validate the arm64 encoder and the first `hello, world`. It is not the product
backend and it does not replace the writer milestone. `osxcross` is not a
supported path: it reintroduces the Apple SDK and still needs a Mac for signing
and notarization.

macOS signing/notarization and iOS builds do use a macOS host. That is a release
gate, not a compiler dependency for Seed-only macOS desktop programs. The full
target, CI and `seed-libs` plan is in [`docs/PLATFORMS.md`](docs/PLATFORMS.md).

## What is missing for native arm64

1. **arm64 code generation.** The backend is x86-64 only (`target.sd` /
   `codegen*`). A new target needs AAPCS64 calling convention, arm64
   instruction encoding, stack frames, calls, aggregates, tasks and atomics.
2. **Mach-O writer/linker.** The repository emits ELF and PE/COFF. macOS needs
   Mach-O segments (`__TEXT`, `__DATA`), `LC_MAIN`, load commands, dynamic
   linking against libSystem, symbol stubs/lazy binding and ad-hoc code signing.
3. **macOS runtime and ABI.** File I/O, mmap/arena growth, process spawn/join,
   task threads, signals, DNS/network and FFI must use the macOS libSystem/POSIX
   ABI instead of Linux syscalls or Win32.
4. **Test and gate portability.** Native goldens are x86-64 ELF; the native
   corpus needs arm64 Mach-O checks. The gate scripts assume GNU `stat`,
   `objdump`, `flock` and ELF fixtures; macOS has BSD `stat`, `otool`/`nm`, and
   no `flock` by default.
5. **`seed-libs` macOS port.** `seed-libs/io` is epoll/Linux-only; the HTTP,
   TLS, DNS and task packages need a macOS backend or a documented subset.

## M1 probe result

A standalone probe (`experiments/macos/macho_arm64_probe.c`) writes a static
Mach-O arm64 hello with the XNU syscall ABI. On macOS 26.6 arm64 the file is
recognized and `codesign --verify` succeeds, but execution is killed with
SIGKILL. `clang -nostdlib` confirms the platform constraint: a dynamic
executable must link with `libSystem.dylib`. M1 therefore needs a dynamic
Mach-O writer (`LC_LOAD_DYLINKER`, `LC_LOAD_DYLIB` libSystem,
`LC_SYMTAB`/`LC_DYSYMTAB`, dyld bind metadata). The project chooses that
dynamic writer for the release path; an arm64 assembly/C bridge may be used
only for M1 scaffolding. The probe is kept as the header/ABI reference and as
the negative result, not as a compiler target.

## Milestones

| Milestone | Scope | Exit |
|---|---|---|
| M0 host | bootstrap/seed0 on arm64; portable `seedbuild.sh`; cross-compiler builds | `seed0` checks and compiles the front end; toolchain builds on macOS |
| M1 hello | `target_macos_arm64` descriptor, Mach-O writer, arm64 encoder for `main`/`print`/`exit` | a signed ad-hoc Mach-O arm64 binary prints `hello, world` |
| M2 core | arithmetic, control flow, functions, structs, arrays, strings, ownership | the core examples pass as Mach-O arm64 |
| M3 runtime | files, arena growth, tasks/pthreads, FFI, network subset | the runtime and `seed-libs` gates have macOS equivalents |
| M4 gates | arm64 goldens, Mach-O header/instruction checks, portable gate scripts | `gates-fast`/`gates-broad` run natively on macOS arm64 |
| M5 x86-64 | x86-64 Mach-O slice, `lipo` universal binary, Intel MacBook validation | a signed universal binary runs on both Apple silicon and Intel |

## Commands on the Mac mini

```sh
cd ~/seed/seed-lang
make -C bootstrap seed0
./bootstrap/seed0 compiler/seedc.sd -- --check examples/01_hello.sd
make toolchain          # builds seed0 + .build/seedc-cross; skips self-host
```

The sibling is at `~/seed/seed-libs` (`../seed-libs` from the language tree).

## Non-goals

- Running the x86-64 ELF under Rosetta or a Linux VM is not a language port.
- Claiming native macOS support before M1/M2 produce and execute a Mach-O arm64
  binary.
- Changing the language semantics or the existing Linux/Windows contracts as
  part of the host milestone.
