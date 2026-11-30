# Requirements

This file lists what the checkout needs to build the compiler and to run its
tests. The commands for each platform are in [BUILDING.md](BUILDING.md).

## Supported hosts and emitted targets

| Host | Compiler host | Emitted programs | Status |
|---|---|---|---|
| Linux x86-64 | yes | static x86-64 Linux ELF by default; PE with `windows` | Supported (reference); primary target |
| Windows x86-64 | yes | PE/COFF x86-64 with `windows` or `windows-gui`; ELF by default | Supported subset (beta); not full parity |
| macOS arm64 | partial: M2/M3 subset via `seed0`; x86-64 cross `seedc` | Mach-O arm64 M2 + M3 file I/O/Result/drop | M1/M2 + M3 file I/O/Result/drop/fs; full runtime/self-host pending |
| macOS x86-64 | not validated as a host | no Mach-O backend | Planned after arm64 |
| Linux or Windows ARM64 | no | no aarch64 backend | Planned |
| Android | no | no ELF/bionic + JNI target | Planned vertical slice |
| iOS | no | no Mach-O/iOS target | Planned vertical slice |
| Bare x86-64 | partial | freestanding/bare target | Experimental; no host build workflow |

The compiler has one x86-64 backend with an ELF layout and a PE/COFF layout.
`seedc` defaults to Linux ELF; pass the `windows` mode word to emit a PE. The
`bare` target is a freestanding subset, not a desktop/macOS target. The macOS
arm64 M2 slice now covers ints, `let`/assignment, arithmetic/comparisons,
`if/else`, `while`, `for i in a..b`, calls, recursion, `print(int)`, struct
locals/fields/copy, fixed arrays with `a[i]`/`len(a)`/bounds panic, string
locals with `print`/`len`/`byte_at`, runtime concat, `bytes` and
UTF-8-validating `str`; `02_fib`, `03_structs`, `08_arrays` and `09_strings`
run natively. The M3 slice
adds `write_file`/`read_file`, `buffer`/`mem_live` with block cleanup, a
128 KiB `__DATA` base plus `mmap` heap growth, `mem_peak` and pthread
int/bytes tasks, int/non-int globals and atomic load/store/add, pthread
mutex/condvar, int channels, IPv4/IPv6 loopback
sockets (`net_listen`/`net_connect`/`net_accept`/`net_read`/`net_try_write`),
IPv4 `getaddrinfo` (`net_resolve`), `clock_monotonic_ms` and `net_random_u16`,
generic enum `match`, `try_open`/`write`/`try_close`,
direct `file`/`resource` drop, enum `file`/`List`/`Buf`/`Map` payload drop,
`List[int]`, `Buf`, `Map[string,int]`, and the `seed-libs/fs` read, write,
ownership, enum-drop, list-drop, bufmap-drop, string, growth, task and
bytes-task consumers plus the `seed-libs/net` IPv4/IPv6 loopback and DNS
consumers.
mmap region reuse, string reclamation, a language-level channel,
`List` beyond `int`, container/API parity, TLS/UDP/IPv6-DNS networking and most of
the runtime are still pending. The target matrix, CI roles and `seed-libs` port
plan are in [docs/PLATFORMS.md](docs/PLATFORMS.md).

The support levels are defined in
[docs/PLATFORMS.md](docs/PLATFORMS.md#support-levels). "Supported subset (beta)"
is a supported contract for the listed areas, not a claim of full library or
platform parity.

## Required tools

| Tool | Needed for | Linux | Windows |
|---|---|---|---|
| C11 compiler | `bootstrap/seed0` and the stage-0 chain | GCC or Clang | MinGW-w64 GCC, or a prebuilt `seed0.exe` |
| Bash 4+ | `tools/*.sh`, `tests/*.sh`, the bootstrap gate | yes | Git Bash only for the POSIX scripts; the PowerShell corpus does not need it |
| GNU make | `make -C bootstrap seed0`, the top-level gates | yes | MinGW make, or invoke GCC directly |
| `sha256sum`, `stat`, `mktemp`, `uname` | `tools/seedbuild.sh` cache keys | coreutils | Git Bash/MSYS2 for the POSIX path |
| POSIX shell utilities (`sed`, `awk`, `grep`, `find`, `cmp`, `diff`) | tests, gates and install helpers | yes | Git Bash/MSYS2 for the POSIX path |
| `jq` | `make docs`, `make budget`, spec/tooling gates | yes | optional; needed by those gates |
| PowerShell 7+ | `bootstrap/tests/run_diff.ps1`, `tests/windows_corpus.ps1` | optional | yes |
| `subst.exe` | Windows corpus absolute-path cases; built into Windows | n/a | yes |
| `gcc` on `PATH` | Windows C fixtures: `rebase_loader`, `ffi`, `net_udp` | n/a | optional; three corpus cases break without it |
| `objdump` (binutils) | `windows_corpus.ps1 -CheckInstructions` | optional | optional |
| Python 3 | `tools/win64_dis.py` and a few developer checks | optional | optional |
| OpenSSL 3 (runtime/dev) | HTTPS/TLS tests and `seed-libs/crypto` integration | optional | optional; DLLs must be beside the executable or on the DLL search path |

`seedbuild.sh` itself does not require Python. Python is not on the required
build path; it is used by optional analysis tools and some library tests.

## Sibling library checkout

The compiler, `bootstrap/` and the hello-world path do **not** need the
libraries. The following need the sibling `../seed-libs` checkout:

- `make libs`;
- `tests/seedc_net.sh` and the Windows HTTP/DNS corpus cases;
- `surface_audit.sh --strict` when it checks library consumers;
- the `sortfield` installed-project consumer.

The repository expects `../seed-libs`, the name reserved for the library
rewrite. The older workspace library checkout is not used by this tree. A temporary
junction or symlink to an existing library tree is acceptable for local test
runs; do not commit it.

`seed-libs` is also the portability layer for a new platform. The compiler owns
the target ABI and runtime primitives; the libraries own the portable packages
and their OS adapters. A target is not supported until its relevant library
packages and tests pass. The package-by-package plan is in
[docs/PLATFORMS.md](docs/PLATFORMS.md#seed-libs-boundary); the library side
records its current status in `../seed-libs/README.md`.

## Target-specific notes

- **Linux:** the reference target. The native gates produce and run static
  x86-64 ELF programs. `make gates-fast` and `make gates-broad` pass; `make
  gates` is the full suite and was not rerun on the current main. OpenSSL 3 is
  required for the HTTPS/TLS integration gates. Linux ARM64 is not implemented.
  `sync`/`channel`/`task` need a low `vm.mmap_min_addr`; HTTP static files need
  Linux `openat2`.
- **Windows:** supported subset (beta), not full parity; see
  [docs/WINDOWS_SUPPORT.md](docs/WINDOWS_SUPPORT.md). PowerShell 7 is required;
  Windows PowerShell 5.1 cannot run the corpus because the scripts use
  `ProcessStartInfo.ArgumentList`. The corpus uses `subst` for Unix-style
  absolute paths; restricted terminals may mark those cases skipped. `beneath`
  and `task_directory_services` also need a session that permits the
  junction/isolated-directory setup. The C fixtures need `gcc` on `PATH`. The
  general `seed-libs/io` event loop and the `sync`/`channel`/`task` library
  backends are Linux-only; raw syscalls/MMIO are unsupported; Windows ARM64 is
  planned.
- **macOS:** M1 hello and the first M2 slice. `make -C bootstrap seed0` builds a
  native Mach-O arm64 stage-0 interpreter and `make toolchain` builds an x86-64
  cross `seedc`; the self-host step is skipped because arm64 macOS cannot
  execute the generated ELF. `seed0 compiler/seedc.sd -- in.sd out macos-arm64`
  emits a dynamic Mach-O arm64 slice for ints, `let`/assignment,
  arithmetic/comparisons, `if/else`, `while`, `for i in a..b`, calls,
  recursion, `print(int)`/string literals, struct locals/fields/copy, fixed
  arrays with `a[i]`/`len(a)`/bounds panic, string locals with
  `print`/`len`/`byte_at`, runtime concat, `bytes`, UTF-8-validating `str`,
  `List[int]`, `Buf` and `Map[string,int]`. The writer emits its own ad-hoc
  `LC_CODE_SIGNATURE`, so no external `codesign` step is required.
  `make macos-arm64-smoke` runs
  `01_hello`, `03_structs`, `08_arrays`, `09_strings`, `04_memory_scope`, string
  locals, runtime concat, UTF-8 validation, heap growth, `mem_peak`, int
  globals, atomic load/store/add, tasks, mutex/condvar, int channels, the
  globals, IPv4/IPv6 loopback and DNS consumers, the clock/random binds,
  general enum `match`, the bounds panic, `02_fib`, an arithmetic program, M3
  file I/O, `try_open`/`write`/`try_close`, container payload drop, and the
  `seed-libs/fs` read/write/ownership/enum-drop/list-drop/bufmap-drop/string/
  growth/task/bytes-task/atomic consumers, plus the load-command checks and the
  checker. mmap
  region reuse, string reclamation, a language-level channel, `List` beyond `int`,
  container/API parity, TLS/UDP/IPv6-DNS networking and most of the runtime are pending. See
  [PORT_MACOS_ARM64.md](PORT_MACOS_ARM64.md) and
  [docs/PLATFORMS.md](docs/PLATFORMS.md). The reference Mac mini uses Apple
  clang, GNU make 3.81, Bash 3.2 (the scripts keep 3.2 compatibility), BSD
  `stat`, `sha256sum` and `jq`.
- **ARM64:** the `macos-arm64` emitter covers the M2 integer/control/calls plus
  struct/array slice; there is no general aarch64 backend or other ARM64 target
  yet.
- **Android and iOS:** no backend, runtime or packaging path exists. They are
  planned vertical slices after desktop macOS; see
  [docs/PLATFORMS.md](docs/PLATFORMS.md).

## Versions used for the reference measurements

The measurements in [BUILDING.md](BUILDING.md) were taken on Windows x86-64
with PowerShell 7.7.0 and a prebuilt stage-0 `seed0.exe`; the project build
records use GCC 16.2.0 on the Linux toolchain host. No exact version pins are
enforced by the build scripts beyond C11 and Bash 4+.

## Repository size

The source checkout is small: about 2.5 MB of tracked files and about 1 MB of
new `.git` history after the reconstruction. Build caches, `build/`,
`.build/`, `.seed-cache/`, `bin/`, `target/`, `dist/` and compiler outputs are
ignored and are never part of the repository.
