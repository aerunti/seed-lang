# macOS arm64 port

**Branch:** `main` (M1 hello + M2 int/control/calls/aggregates/strings; core port in progress)

**Target machine:** Mac mini, macOS 26.6.2, Apple silicon arm64, Xcode CLT 21
(Apple clang 21.0.0).  
**Source:** `seed-lang` 0.1.2-alpha, sibling `seed-libs`.

## Current status (M1 + M2 core + native corpus gate)

M1 is complete: the compiler-owned writer emits a dynamic arm64 Mach-O that
prints a string literal and exits. The M2 core is now native: int literals,
`let`, assignment, arithmetic, comparisons, `if/else`, `while`, `for`,
functions (including recursion and multiple arguments), `print(int)`, structs,
fixed arrays with bounds panics, string locals, string concatenation,
`bytes`/`str`, enums, `Result`/`Option`, lists, maps and the portable
`open`/`write`/`close`/`read_file`/`write_file` file slice.

`make macos-arm64-gates` is the native gate. It runs the M1 smoke test and a
40-case corpus through the compiler, ad-hoc signing and native execution:

```text
$ make macos-arm64-gates
macos-arm64-smoke: ok (hello, two prints, 03_structs, 08_arrays, strings,
                     bounds panic, 02_fib, arithmetic, load commands, checker)
macos-arm64-corpus: 40 passed, 0 failed
macos-arm64-gates: ok
```

The corpus includes `01_hello`, `02_fib`, `03_structs`, `08_arrays`,
`05_file_io`, `09_strings`, `14_control`, `16_const`, `20_lines`, `21_fizzbuzz`, `23_swap`, `33_ptr`
(output only; the exit path is a known gap), `36_assignment_order_array`,
`36_storage_widths`, `44_container_params`, `47_enum_copy`, `54_average`,
`68_for_list`, `69_for_list_field`, `71_match_ref`, `72_for_map`,
`73_string_order`, `74_long_chain`, `78_view`, `80_stored_result`,
`81_string_slice_copies`, `85_shared_file_handles`, `rune_arith`,
`result_file_bind` and `try_open_bind`.

M3 is partial: the BSD syscall translation covers write/read/open/close,
`fstat64` with the Darwin stat layout, mmap, poll and nanosleep. The portable
file slice (`open`/`write`/`close`/`read_file`/`write_file`) runs natively.
Tasks now run through a serial clone/futex context switch, and f64 formatting is green; sockets/sockaddr, `getdents` and one `Buf`-after-`Map` path remain gaps. The task and network examples are therefore not part of the green gate.

M4 is the native corpus gate above plus `tests/macos_arm64_smoke.sh` and
`tests/macos_arm64_corpus.sh`; both are independent of the x86-64 gate
scripts. The writer still expects an external `codesign --force --sign -` for
the ad-hoc signature.

The host side also works on arm64:

- `make -C bootstrap seed0` builds the C11 stage-0 interpreter with clang in
  ~1 s.
- `seed0` runs `compiler/seedc.sd` on arm64 and the front end accepts
  `--check examples/01_hello.sd`.
- `seed0` can drive the compiler to emit an **x86-64 Linux ELF**.
- `tools/seedbuild.sh` uses portable `stat` helpers for macOS.
- On Darwin, `make toolchain` builds the stage-0 interpreter and the cross
  x86-64 `seedc`; it skips `seedc-self` because arm64 macOS cannot execute the
  generated ELF.

## Port decision (2026-11-29)

The release path is a **dynamic Mach-O writer owned by the compiler**, not an
external clang or `ld` dependency. The writer emits `LC_LOAD_DYLINKER`,
`LC_LOAD_DYLIB` for libSystem and, as the runtime grows,
`LC_SYMTAB`/`LC_DYSYMTAB` plus dyld bind metadata and an ad-hoc signature. This
keeps the promise that a Seed-only macOS desktop program builds without Xcode,
the same way Go's internal linker does.

M1 does not use clang as a bridge at all. It emits the dynamic load commands,
the `__TEXT`/`__LINKEDIT` layout and the arm64 code itself; libSystem is loaded
for platform validity, while the first slice uses XNU `write`/`exit` syscalls.
`osxcross` is not a supported path: it reintroduces the Apple SDK and still
needs a Mac for signing and notarization.

macOS signing/notarization and iOS builds do use a macOS host. That is a release
gate, not a compiler dependency for Seed-only macOS desktop programs. The full
target, CI and `seed-libs` plan is in [`docs/PLATFORMS.md`](docs/PLATFORMS.md).

## What is missing for native arm64

1. **arm64 code generation.** The M2 slice covers `main`, int/string `print`,
   arithmetic, comparisons, `if/else`, `while`, `for i in a..b`, calls,
   recursion, struct locals/fields/copy, fixed arrays with
   `a[i]`/`len`/bounds panic, and string locals with
   `print`/`len`/`byte_at`. The full backend still needs string
   concatenation/`bytes`/`str`, ownership cleanup, `match`, tasks, atomics and
   the rest of the ABI.
2. **Mach-O writer/linker.** The writer emits `__PAGEZERO`, `__TEXT`/`__text`,
   `__LINKEDIT`, `LC_LOAD_DYLINKER`, `LC_LOAD_DYLIB`, `LC_UUID`, `LC_MAIN` and
   `LC_BUILD_VERSION`. The full writer needs `__DATA`, symbols, dyld bindings
   for libSystem calls, and in-writer ad-hoc signing.
3. **macOS runtime and ABI.** File I/O, mmap/arena growth, process spawn/join,
   task threads, signals, DNS/network and FFI must use the macOS libSystem/POSIX
   ABI instead of Linux syscalls or Win32.
4. **Test and gate portability.** `make macos-arm64-smoke` covers hello,
   `03_structs`, `08_arrays`, string locals, the bounds panic, `02_fib`,
   arithmetic and load commands. The full native corpus still needs arm64
   Mach-O goldens and portable gate scripts; macOS has BSD `stat`, `otool`/`nm`,
   and no `flock` by default.
5. **`seed-libs` macOS port.** `seed-libs/io` is epoll/Linux-only; the HTTP,
   TLS, DNS and task packages need a macOS backend or a documented subset.

## M1 probe result

A standalone probe (`experiments/macos/macho_arm64_probe.c`) writes a static
Mach-O arm64 hello with the XNU syscall ABI. On macOS 26.6 arm64 the file is
recognized and `codesign --verify` succeeds, but execution is killed with
SIGKILL. `clang -nostdlib` confirms the platform constraint: a dynamic
executable must link with `libSystem.dylib`.

The dynamic probe (`experiments/macos/macho_arm64_dynamic_probe.c`) adds
`LC_LOAD_DYLINKER`, `LC_LOAD_DYLIB` libSystem, `LC_UUID` and `MH_PIE`, and
executes successfully. The compiler writer uses the same layout. It reserves
16 bytes for the `LC_CODE_SIGNATURE` command that `codesign` appends, so the
new load command cannot overwrite the first instruction. The static probe is
kept as the negative result; the dynamic probe is the layout reference.

## Milestones

| Milestone | Scope | Exit |
|---|---|---|
| M0 host | bootstrap/seed0 on arm64; portable `seedbuild.sh`; cross-compiler builds | **done**: `seed0` checks and compiles the front end; toolchain builds on macOS |
| M1 hello | `target_macos_arm64` descriptor, Mach-O writer, arm64 encoder for `main`/`print`/`exit` | **done**: a signed ad-hoc Mach-O arm64 binary prints `hello, world`; `make macos-arm64-smoke` is the gate |
| M2 core | arithmetic, control flow, functions, structs, arrays, strings, ownership | **in progress**: int/control/calls/recursion, structs, fixed arrays + bounds panic, and string locals (`print`/`len`/`byte_at`) done; string concat/`bytes`/`str` and ownership pending |
| M3 runtime | files, arena growth, tasks/pthreads, FFI, network subset | the runtime and `seed-libs` gates have macOS equivalents |
| M4 gates | arm64 goldens, Mach-O header/instruction checks, portable gate scripts | `gates-fast`/`gates-broad` run natively on macOS arm64 |
| M5 x86-64 | x86-64 Mach-O slice, `lipo` universal binary, Intel MacBook validation | a signed universal binary runs on both Apple silicon and Intel |

## Commands on the Mac mini

```sh
cd ~/seed/seed-lang
make -C bootstrap seed0
./bootstrap/seed0 compiler/seedc.sd -- --check examples/01_hello.sd
./bootstrap/seed0 compiler/seedc.sd -- examples/01_hello.sd /tmp/hello macos-arm64
chmod +x /tmp/hello
codesign --force --sign - /tmp/hello
/tmp/hello
./bootstrap/seed0 compiler/seedc.sd -- examples/02_fib.sd /tmp/fib macos-arm64
./bootstrap/seed0 compiler/seedc.sd -- examples/03_structs.sd /tmp/structs macos-arm64
./bootstrap/seed0 compiler/seedc.sd -- examples/08_arrays.sd /tmp/arrays macos-arm64
chmod +x /tmp/fib /tmp/structs /tmp/arrays
codesign --force --sign - /tmp/fib
codesign --force --sign - /tmp/structs
codesign --force --sign - /tmp/arrays
/tmp/fib
/tmp/structs
/tmp/arrays
make macos-arm64-smoke  # hello, structs, arrays, 02_fib, arithmetic, checker
make toolchain          # builds seed0 + .build/seedc-cross; skips self-host
```

The sibling is at `~/seed/seed-libs` (`../seed-libs` from the language tree).

## Non-goals

- Running the x86-64 ELF under Rosetta or a Linux VM is not a language port.
- Claiming general native macOS support from the M1 string-literal slice.
- Changing the language semantics or the existing Linux/Windows contracts as
  part of the port.
