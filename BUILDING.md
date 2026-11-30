# Building seed-lang

[REQUIREMENTS.md](REQUIREMENTS.md) lists the tools. This file gives the commands
for each supported platform and records the timings measured on the reference
checkout.

## Linux x86-64

**Reference target.** The primary path builds the C11 stage-0 interpreter, then
uses it to build the Seed compiler. All commands run from the repository root.

```sh
make -C bootstrap seed0
bash tools/seedbuild.sh build compiler/seedc.sd --out /tmp/seedc --cache /tmp/seedcache
chmod +x /tmp/seedc

/tmp/seedc examples/01_hello.sd /tmp/hello
chmod +x /tmp/hello
/tmp/hello
```

`tools/seedbuild.sh` builds `bootstrap/seed0` when needed, so the explicit
`make -C bootstrap seed0` is optional. To install the toolchain:

```sh
bash tools/seed_install.sh /tmp/seed-prefix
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
make gates-full                  # broad + cold chain + R8 + self-host + seedbuild
make gates                       # alias for gates-full
make cold-chain                  # explicit cc -> seed0 -> S1 rebuild
make libs                        # optional: needs ../seed-libs
```

`gates-fast` and `gates-broad` reuse the `toolchain` target (`seed0`, `seedc`,
`seedc-self`) through `SEED0`/`SEEDC`/`SEEDC_SELF`/`SEEDC_NATIVE`. `gates-full`
adds the cold-chain bootstrap, R8, self-host and the seedbuild cache-integrity
gate. `JOBS=N` can parallelize independent broad gates; the default is 1. The
HTTPS/TLS gates also need OpenSSL 3, and library-dependent gates need the sibling
`../seed-libs` checkout.

## Windows x86-64

**Supported subset (beta), not full parity.** The PowerShell path does not
require Git Bash or GNU make. You need PowerShell 7 and either a prebuilt
`bootstrap\seed0.exe` or a C11 compiler to build it. The documented gaps are in
[docs/WINDOWS_SUPPORT.md](docs/WINDOWS_SUPPORT.md); the support-level definitions
are in [docs/PLATFORMS.md](docs/PLATFORMS.md#support-levels).

### Build the stage-0 interpreter

With MinGW-w64 GCC on `PATH`:

```powershell
gcc -std=c11 -O2 -Wall -Wextra -Ibootstrap -o bootstrap\seed0.exe `
  bootstrap\main.c bootstrap\common.c bootstrap\lexer.c bootstrap\parser.c `
  bootstrap\values.c bootstrap\interp.c
```

Alternatively, use a `seed0.exe` built from the same `bootstrap/` sources. The
binary is an artifact and is not tracked by the repository.

### Compile a PE with the stage-0 interpreter

```powershell
.\bootstrap\seed0.exe compiler\seedc.sd -- examples\01_hello.sd hello.exe windows
.\hello.exe
```

The three arguments after `--` are the source, the output and the target mode.
`windows` selects PE/COFF; the stage-0 path compiles `compiler/seedc.sd` first
and then the requested program.

### Self-host the compiler

```powershell
.\bootstrap\seed0.exe compiler\seedc.sd -- compiler\seedc.sd seedc.exe windows
.\seedc.exe examples\01_hello.sd hello-self.exe windows
.\hello-self.exe
```

The generated `seedc.exe` is a Windows PE. It defaults to Linux ELF output; pass
`windows` to emit a PE. A hello program compiled this way is a valid Windows
executable.

### Tests on Windows

```powershell
pwsh -NoProfile -File .\bootstrap\tests\run_diff.ps1
pwsh -NoProfile -File .\tests\windows_corpus.ps1 -Seed0 .\bootstrap\seed0.exe
```

PowerShell 7 is required; Windows PowerShell 5.1 fails on
`ProcessStartInfo.ArgumentList`. Use `-CheckInstructions` when `objdump` is on
`PATH`. The corpus uses `subst` for Unix-style absolute paths and needs `gcc` for
three C fixtures (`rebase_loader`, `ffi`, `net_udp`). The HTTP/DNS cases need the
sibling `../seed-libs` checkout; without it those cases report compile breaks.

A restricted terminal may skip the absolute-path cases or break
`beneath`/`task_directory_services`; run from a normal Windows Terminal session
with junction/isolated-directory support.

## macOS and ARM64

**M1 hello plus an M2 slice; the general arm64 backend is still in progress.**
The compiler emits a dynamic Mach-O arm64 image for ints, `let`/assignment,
arithmetic/comparisons, `if/else`, `while`, `for i in a..b`, calls, recursion,
`print(int)`/string literals, struct locals/fields/copy, fixed arrays with
`a[i]`/`len(a)`/bounds panic, string locals with `print`/`len`/`byte_at`, and
runtime concat, `bytes`, UTF-8-validating `str`, plus generic enum `match`. The
M3 slice adds `write_file`/`read_file`, `buffer`/`mem_live` with block cleanup,
a 128 KiB `__DATA` base plus `mmap` heap growth, `mem_peak` and pthread
int/bytes tasks, int/non-int globals and atomic load/store/add, IPv4/IPv6 loopback sockets,
`List[int]`, `Buf`, `Map[string,int]`,
`try_open`/`write`/`try_close`, container payload drop and the `seed-libs/fs`
read, write, ownership, enum-drop, list-drop, bufmap-drop, string, growth and
task/bytes-task consumers, plus the `seed-libs/net` IPv4/IPv6 loopback consumers. The heap
grows through `mmap` and `mem_peak` is available, but
mmap regions are not reused and strings are not individually reclaimed. Tasks
use libSystem `pthread_create`/`pthread_join`, return `int` or `bytes`, share
the process address space, and are joined explicitly or at scope exit. Globals
(int, string, List[int], Buf, Map[string,int]) carry their initial values and
container globals are dropped at program exit, and
`atomic_load`/`atomic_store`/`atomic_add` are the shared-state path inside a
task; `sync_mutex_*`/`sync_cond_*` add libSystem mutex and condition-variable
handles, and the `chan_*` target names add a bounded int channel; a
language-level channel type is still pending. The network slice is IPv4/IPv6
loopback through libSystem, with the
two-argument address form and IPv4 `getaddrinfo` supported; TLS, UDP and IPv6
DNS still pending. `List` beyond `int`,
container/API parity and most of the macOS runtime/`seed-libs` port are not
done.

Build the host and run the native gate:

```sh
make -C bootstrap seed0
make macos-arm64-smoke
```

Compile and run programs:

```sh
./bootstrap/seed0 compiler/seedc.sd -- examples/01_hello.sd /tmp/hello macos-arm64
./bootstrap/seed0 compiler/seedc.sd -- examples/03_structs.sd /tmp/structs macos-arm64
./bootstrap/seed0 compiler/seedc.sd -- examples/08_arrays.sd /tmp/arrays macos-arm64
./bootstrap/seed0 compiler/seedc.sd -- examples/02_fib.sd /tmp/fib macos-arm64
chmod +x /tmp/hello /tmp/structs /tmp/arrays /tmp/fib
/tmp/hello
/tmp/structs
/tmp/arrays
/tmp/fib
```

The writer emits its own ad-hoc `LC_CODE_SIGNATURE`; no `codesign` step is
needed to run these binaries.

The host toolchain also builds `.build/seedc-cross`, an x86-64 ELF, and skips
self-host because arm64 macOS cannot execute it:

```sh
make toolchain          # seed0 + x86-64 cross seedc; skips self-host on Darwin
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
| `macos-arm64` | dynamic Mach-O arm64 M2 slice (ints, control, calls, recursion, structs, arrays, strings/bytes, print) |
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
| `seedbuild.sh build compiler/seedc.sd` | 3,492,664-byte `seedc` (cold cache) | **57.25 s** |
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
| `windows_corpus.ps1` without `../seed-libs` | 119 cases: 110 ok, 1 refused, 8 breaks | **36.95 s** |
| `windows_corpus.ps1` with a temporary `seed-libs` junction | 119 cases: 113 ok, 1 refused, 5 breaks | **71.50 s** |

The breaks in the first corpus run were: three missing `../seed-libs` compile
paths, three missing `gcc` C-fixture cases, plus `beneath` and
`task_directory_services` in this test session. With the library junction,
only the three `gcc` cases and those two session-specific cases remained. The
junction was removed after the run; it is a test fixture, not a tracked or
permanent checkout.

`gates-broad` completed on this host in **796 s** (~13.3 min) and reported
`gates-broad: ok`, including mutation, truncation, fuzz, tasks, network/IO,
installation and packaging. The previous broad gate was interrupted after
>15 min when every test rebuilt the compiler; the shared `toolchain` is the
difference. A cold `gates-fast` adds the ~57 s compiler build; with the toolchain
warm it is **113 s**. The full `gates-full` (cold chain + R8 + self-host +
seedbuild) was not run in this session. `make gates` remains the authoritative
Linux suite; the Windows corpus is the authoritative Windows PE suite.
