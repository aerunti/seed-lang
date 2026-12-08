# Building seed-lang

[REQUIREMENTS.md](REQUIREMENTS.md) lists the tools. This file gives the commands
for each supported platform and records the timings measured on the reference
checkout.

## Linux x86-64

**Reference target.** The primary path builds the C11 stage-0 interpreter, then
uses it to build the Seed compiler. All commands run from the repository root.

```sh
make -C bootstrap seed0
bootstrap/seed0 tools/seed/seedbuild.sd -- build compiler/seedc.sd --out /tmp/seedc --cache /tmp/seedcache
chmod +x /tmp/seedc

/tmp/seedc examples/01_hello.sd /tmp/hello
chmod +x /tmp/hello
/tmp/hello
```

`tools/seed/seedbuild.sd` is interpreted by `seed0` on the cold path (the
explicit `make -C bootstrap seed0` above builds it). To install the toolchain:

```sh
make install PREFIX=/tmp/seed-prefix
export PATH=/tmp/seed-prefix/bin:$PATH
seed --version
```

The compiler emits static x86-64 Linux ELF by default. A program that declares
`extern fn` uses the system ELF loader and the named shared libraries.

### Tests on Linux

```sh
make gates-smoke                 # documentation, language budget, target ABI
make gates-fast                  # core compiler corpus + surface-exists
make gates-broad                 # complete behavior matrix
make gates-full                  # broad + cold chain + compiler + self-host + seedbuild
make gates                       # alias for gates-full
make cold-chain                  # explicit cc -> seed0 -> S1 rebuild
make libs                        # optional: needs ../seed-libs
```

`gates-fast` and `gates-broad` reuse the `toolchain` target (`seed0`, `seedc`,
`seedc-self`) through `SEED0`/`SEEDC`/`SEEDC_SELF`/`SEEDC_NATIVE`. `gates-full`
adds the cold-chain bootstrap, compiler, self-host and the seedbuild cache-integrity
gate. `JOBS=N` can parallelize independent broad gates; the default is 1. The
HTTPS/TLS gates also need OpenSSL 3, and library-dependent gates need the sibling
`../seed-libs` checkout.

## Windows x86-64

**Supported subset (beta), not full parity.** The Windows path uses
**PowerShell 7 only**; it does not require Git Bash, MSYS2, GNU make or the
POSIX shell tools. You need PowerShell 7 and either a prebuilt
`bootstrap\seed0.exe` or a C11 compiler (MinGW-w64 GCC) to build it. The
single Windows quickstart, including the release path and the exact MinGW
install, is [docs/WINDOWS.md](docs/WINDOWS.md). The
documented gaps are in [docs/WINDOWS_SUPPORT.md](docs/WINDOWS_SUPPORT.md); the
support-level definitions are in
[docs/PLATFORMS.md](docs/PLATFORMS.md#support-levels).

### Build and install with PowerShell

```powershell
.\bootstrap\seed0.exe .\tools\seed\seedbuild.sd -- build .\compiler\seedc.sd --out .\.build\seedc.exe
.\bootstrap\seed0.exe .\tools\seed\seed_install.sd -- .\prefix
$env:PATH = "$PWD\prefix\bin;$env:PATH"
seed --version
seed .\examples\01_hello.sd -o .\hello.exe
.\hello.exe
```

The installer builds `bootstrap\seed0.exe` when needed, then builds
`seedc.exe` through the cached Seed build path. The installed launcher is
`prefix\bin\seed.cmd`, which runs `prefix\bin\seed.ps1`; it supports both the
project commands (`new`, `init`, `check`, `build`, `run`, `test`, `pkg`) and the
legacy single-file form.

To build the compiler without installing it:

```powershell
.\bootstrap\seed0.exe .\tools\seed\seedbuild.sd -- build .\compiler\seedc.sd `
  --out .\.build\seedc.exe --cache .\.build\seed-cache
.\.build\seedc.exe .\examples\01_hello.sd .\hello.exe windows
.\hello.exe
```

### Tests on Windows

```powershell
pwsh -NoProfile -File .\tests\gates.ps1 -CheckInstructions
```

`tests\gates.ps1` runs the stage-0 differential, the Windows PE corpus and the
HTTP signal integration. It uses `ProcessStartInfo.ArgumentList`, so PowerShell
7 is required; Windows PowerShell 5.1 is not supported. The corpus uses `subst`
for Unix-style absolute paths and needs `gcc` for three C fixtures
(`rebase_loader`, `ffi`, `net_udp`). The HTTP/DNS cases need the sibling
`..\seed-libs` checkout; without it those cases report compile breaks. The
workspace also accepts `..\libs` during the rename.

A restricted terminal may skip the absolute-path cases or break
`beneath`/`task_directory_services`; run from a normal Windows Terminal session
with junction/isolated-directory support.

### Library tests on Windows

From the sibling library checkout:

```powershell
cd ..\seed-libs
..\seed-lang\.build\seedc.exe run-tests-windows.sd run-tests-windows.exe windows
.\run-tests-windows.exe
```

`run-tests-windows.sd` (compiled once with the native compiler) reads
`tests/units.txt` and compiles the portable package tests, then runs each one
and checks for `ok`. The Linux-only `io`, `sync`, `channel`, `task` and `mem`
packages and the shell integration suites are reported as skipped; pass
`--include-linux-only` to try them explicitly.

## macOS and ARM64

**M1 hello plus an M2 slice; the general arm64 backend is still in progress.**
The compiler emits a dynamic Mach-O arm64 image for ints, `let`/assignment,
arithmetic/comparisons, `if/else`, `while`, `for i in a..b`, calls, recursion,
`print(int)`/string literals, struct locals/fields/copy, fixed arrays with
`a[i]`/`len(a)`/bounds panic, and string locals with `print`/`len`/`byte_at`.
String concat/`bytes`/`str`, ownership and the macOS runtime/`seed-libs` port
are not done.

Build the host and run the native gate:

```sh
make -C bootstrap seed0
make macos-arm64-smoke
make macos-x86-64-smoke
make macos-x86-64-gates       # smoke + shared corpus + self-host fixed point
```

Compile and run programs:

```sh
./bootstrap/seed0 compiler/seedc.sd -- examples/01_hello.sd /tmp/hello macos-arm64
./bootstrap/seed0 compiler/seedc.sd -- examples/03_structs.sd /tmp/structs macos-arm64
./bootstrap/seed0 compiler/seedc.sd -- examples/08_arrays.sd /tmp/arrays macos-arm64
./bootstrap/seed0 compiler/seedc.sd -- examples/02_fib.sd /tmp/fib macos-arm64
chmod +x /tmp/hello /tmp/structs /tmp/arrays /tmp/fib
codesign --force --sign - /tmp/hello   # until the writer signs in-process
codesign --force --sign - /tmp/structs
codesign --force --sign - /tmp/arrays
codesign --force --sign - /tmp/fib
/tmp/hello
/tmp/structs
/tmp/arrays
/tmp/fib
```

On macOS the host toolchain builds a native Mach-O `seedc` with the platform
writer (`macos-arm64` on Apple Silicon, `macos-x86-64` on Intel) and runs the
self-host step, so the same commands work on both Macs:

```sh
make toolchain          # seed0 + native seedc + self-host on Darwin
```

The release path is a compiler-owned dynamic Mach-O writer, not `osxcross` or a
clang dependency. See [PORT_MACOS_ARM64.md](PORT_MACOS_ARM64.md) for the M1/M2
result and [docs/PLATFORMS.md](docs/PLATFORMS.md) for the target matrix, CI
topology and `seed-libs` port plan.

## Target selection

| Mode word | Output |
|---|---|
| (omitted) | static x86-64 Linux ELF |
| `windows` | PE/COFF x86-64 console executable |
| `windows-gui` | PE/COFF x86-64 GUI subsystem executable |
| `macos-arm64` | dynamic Mach-O arm64 M2 slice (ints, control, calls, recursion, structs, arrays, string locals, print) |
| `bare` | freestanding/bare x86-64 target; experimental |

The target mode is an argument to the compiler program run by `seed0`, or to
`seedc`:

```sh
seedc input.sd output.exe windows
```

## Reference measurements (2026-11-29)

### Linux x86-64 (evolua)

Measured in a temporary clone at `/tmp/seed-lang-test`, with `../seed-libs`
symlinked to the current library checkout for the library-dependent cases:

| Step | Result | Time |
|---|---|---:|
| `make -C bootstrap seed0` | 74,640-byte stage-0 | **1.08 s** |
| `seedbuild.sd build compiler/seedc.sd` | 3,492,664-byte `seedc` (cold cache) | **57.25 s** |
| `seedc --check examples/01_hello.sd` | exit 0 | **0.001 s** |
| Compile/run `01_hello.sd` | ELF, `hello, world` | **0.001 s** |
| `make gates-smoke` | docs/budget/surface ok | **3.74 s** |
| `make test-native` (cold chain) | **293/293 pass** | **55.30 s** |
| `make gates-fast` (warm toolchain) | **293/293**, `gates-fast: ok` | **113 s** |
| `make gates-broad` | `gates-broad: ok` | **796 s (13.3 min)** |
| `make gates-full` | not run in this session | — |

### Windows x86-64

Measured with PowerShell 7.7.0 and a prebuilt `bootstrap/seed0.exe`:

| Step | Result | Time |
|---|---|---:|
| Self-host `seedc.exe` | PE, 4,461,056 bytes | **99.12 s** |
| `seedc --check examples/01_hello.sd` | exit 0 | **0.04 s** |
| Compile `01_hello.sd` to PE | 195,072 bytes | **0.02 s** |
| Run the PE | `hello, world` | immediate |
| `tests/gates.ps1` (latest recorded corpus) | cases=125, ok=124, refused=1, gaps=0, breaks=0, skipped=0 | — |

The 125-case result is recorded in
[docs/WINDOWS_PORT.md](docs/WINDOWS_PORT.md). Earlier 119-case runs reported
breaks for a missing library sibling and missing `gcc` fixtures; those are
historical and are superseded by the PowerShell gate.

`gates-broad` completed on this host in **796 s** (~13.3 min) and reported
`gates-broad: ok`, including mutation, truncation, fuzz, tasks, network/IO,
installation and packaging. The previous broad gate was interrupted after
>15 min when every test rebuilt the compiler; the shared `toolchain` is the
difference. A cold `gates-fast` adds the ~57 s compiler build; with the toolchain
warm it is **113 s**. The full `gates-full` (cold chain + compiler + self-host +
seedbuild) was not run in this session. `make gates` remains the authoritative
Linux suite; the Windows corpus is the authoritative Windows PE suite.
