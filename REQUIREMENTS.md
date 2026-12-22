# Requirements

This file lists what the checkout needs to build the compiler and to run its
tests. The commands for each platform are in [BUILDING.md](BUILDING.md).

## Supported hosts and emitted targets

| Host | Compiler host | Emitted programs | Status |
|---|---|---|---|
| Linux x86-64 | yes | static x86-64 Linux ELF by default; PE with `windows` | Supported (reference); primary target |
| Windows x86-64 | yes | PE/COFF x86-64 with `windows` or `windows-gui`; ELF by default | Supported subset (beta); not full parity |
| macOS arm64 | partial: M2 subset via `seed0`; x86-64 cross `seedc` | Mach-O arm64 M2 subset (int/control/calls/structs/arrays/strings) | M1 + M2 slice; runtime/self-host pending |
| macOS x86-64 | not validated as a host | Mach-O x86-64 core subset (int/control/calls/structs/arrays/buffers/strings) | M5 core subset; files/sockets/tasks/FFI pending |
| Linux or Windows ARM64 | no | no aarch64 backend | Planned |
| Android | no | no ELF/bionic + JNI target | Planned vertical slice |
| iOS | no | no Mach-O/iOS target | Planned vertical slice |
| Bare x86-64 | partial | freestanding/bare target | Experimental; no host build workflow |

The compiler has one x86-64 backend with an ELF layout and a PE/COFF layout.
`seedc` defaults to Linux ELF; pass the `windows` mode word to emit a PE. The
`bare` target is a freestanding subset, not a desktop/macOS target. The macOS
arm64 M2 slice now covers ints, `let`/assignment, arithmetic/comparisons,
`if/else`, `while`, `for i in a..b`, calls, recursion, `print(int)`, struct
locals/fields/copy, fixed arrays with `a[i]`/`len(a)`/bounds panic, and string
locals with `print`/`len`/`byte_at`; `02_fib`, `03_structs` and `08_arrays`
run natively. String concat/`bytes`/`str`, ownership and the runtime are still
pending. The target matrix, CI roles and `seed-libs` port plan are in
[docs/PLATFORMS.md](docs/PLATFORMS.md).

The support levels are defined in
[docs/PLATFORMS.md](docs/PLATFORMS.md#support-levels). "Supported subset (beta)"
is a supported contract for the listed areas, not a claim of full library or
platform parity.

## Required tools

| Tool | Needed for | Linux | Windows |
|---|---|---|---|
| C11 compiler | `bootstrap/seed0` and the stage-0 chain | GCC or Clang | MinGW-w64 GCC, or a prebuilt `seed0.exe` |
| PowerShell 7+ | the installed `seed` launcher (`seed.ps1`); build, gates and library tests are Seed | optional | **required for the launcher** |
| Bash 4+ | Linux/macOS `tools/*.sh`, `tests/*.sh` and the bootstrap gate | yes | **not required**; the Windows path is Seed tools |
| GNU make | Linux/macOS `make -C bootstrap seed0` and gates | yes | not required on Windows; `seed0.exe` plus the Seed builder build directly |
| `sha256sum`, `stat`, `mktemp`, `uname` | `tools/seedbuild.sh` cache keys | coreutils | not required on Windows; `tools/seed/seedbuild.sd` uses pure-Seed SHA-256 |
| POSIX shell utilities (`sed`, `awk`, `grep`, `find`, `cmp`, `diff`) | Linux/macOS tests, gates and install helpers | yes | **not required** on Windows |
| `jq` | `make docs`, `make budget`, spec/tooling gates | yes | optional; those gates are Linux/macOS |
| `subst.exe` | Windows corpus absolute-path cases; built into Windows | n/a | yes |
| `gcc` on `PATH` | Windows C fixtures: `rebase_loader`, `ffi`, `net_udp` | n/a | optional; three corpus cases break without it |
| `objdump` (binutils) | `tests/windows_corpus.ps1 -CheckInstructions` | optional | optional |
| Python 3 | a few developer checks and library-test oracles | optional | optional |
| OpenSSL 3 (runtime/dev) | HTTPS/TLS tests and `seed-libs/crypto` integration | optional | optional; DLLs must be beside the executable or on the DLL search path |

`tools/seed/seedbuild.sd` does not require Python. Python is
not on the required build path; it is used by optional analysis tools and some
library tests.

## Sibling library checkout

The compiler, `bootstrap/` and the hello-world path do **not** need the
libraries. The following need the sibling `../seed-libs` checkout:

- `make libs`;
- `tests/seedc_net.sh` and the Windows HTTP/DNS corpus cases;
- `surface_audit.sh --strict` when it checks library consumers;
- the `sortfield` installed-project consumer.

The repository expects `../seed-libs`. The environment variables `SEED_LIBS`
(for seed-lang) and `SEED_LANG` (for seed-libs) override the sibling lookup.
A temporary junction or symlink to an existing library tree is acceptable for
local test runs; do not commit it.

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
  `sync`/`channel`/`task` run on stock kernels: the boot-time MMIO window is
  best-effort on hosted targets (2026-12-09), so `vm.mmap_min_addr` no longer
  matters. HTTP static files need Linux `openat2` (kernel 5.6+).
- **Windows:** supported subset (beta), not full parity; see
  [docs/WINDOWS_SUPPORT.md](docs/WINDOWS_SUPPORT.md). The Windows tooling is
  Seed: `tools/seed/seedbuild.sd`, `tests/gates/seed_windows_corpus.sd` and
  `seed-libs/run-tests-windows.sd`; the installer and the installed `seed`
  launcher are Seed plus `bootstrap\seed0.exe` (the launcher is the generated
  `seed.ps1`, so PowerShell 7 is required to run it). Git Bash, MSYS2, GNU make
  and the POSIX shell tools are not part of the Windows contract. The corpus
  uses `subst` for Unix-style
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
  arrays with `a[i]`/`len(a)`/bounds panic, and string locals with
  `print`/`len`/`byte_at`. `codesign --force --sign -` is required until the
  writer signs in-process. `make macos-arm64-smoke` runs `01_hello`,
  `03_structs`, `08_arrays`, string locals, the bounds panic, `02_fib`, an
  arithmetic program, the load-command checks and the checker. String
  concat/`bytes`/`str`, ownership and the runtime are pending. See
  [PORT_MACOS_ARM64.md](PORT_MACOS_ARM64.md) and
  [docs/PLATFORMS.md](docs/PLATFORMS.md). The reference Mac mini uses Apple
  clang, GNU make 3.81, Bash 3.2 (the scripts keep 3.2 compatibility), BSD
  `stat`, `sha256sum` and `jq`.
- **macOS x86-64 (M5, now self-hosting):** `seed0 compiler/seedc.sd -- in.sd
  out macos-x86-64` reuses the x86-64 walker and wraps its code/data in a
  dynamic Mach-O. The target adds a BSD syscall trampoline (Darwin numbers are
  the Linux service | `0x2000000`, with the argument registers saved around
  the trap), a static desk because Darwin owns `gs`, a non-PIE image at
  `0x10000000`/`0x20000000` because the walker emits 32-bit absolute data
  moves, and a self-contained 4 KiB SHA-256 ad-hoc signature. The trampoline
  translates `open` flags, the `struct stat` size field, `sockaddr_in`/
  `sockaddr_in6` and the socket option numbers, so `write_file`/`read_file`
  and TCP loopback work without clang or the SDK. An `LC_DYLD_INFO_ONLY` bind
  stream fills each `extern fn` GOT slot from libSystem, so a basic FFI call
  works without the system loader; libraries outside libSystem are refused.
  `spawn` runs on libSystem pthreads: the task stub stores its desk in a
  pthread key, and a register-preserving helper reads it back for every
  allocation, so tasks keep their own arena. `make macos-x86-64-smoke` runs
  `01_hello`, `02_fib`, `03_structs`, `04_memory_scope`, `08_arrays`,
  `09_strings`, `25_spawn`, `27_join_implicit`, `35_task_lexical_scope`, a
  file round-trip, a server/client TCP pair, an `abs` extern and a
  spawn+FFI task; on Apple Silicon it also builds and runs arm64+x86-64
  `lipo` universal hello, spawn, file and socket programs. It checks the load
  commands and signature and asserts the out-of-scope refusals.
  `make macos-x86-64-corpus` runs the same 370-case shared corpus through the
  x86-64 Mach-O (370 pass, no skips) and adds args(), read_dir(), UDP and
  net_accept_wait cases. A request past the 64 MiB static heap grows through
  Darwin `mmap` (service 9 -> 197, `MAP_ANON` 0x1002); `fstat64` (339) supplies
  the size so ordinary files no longer take the grow-to-EOF path. `make
  macos-x86-64-selfhost` proves the fixed point: the C bootstrap emits gen1,
  gen1 emits gen2, and gen2 emits gen3 with gen2 == gen3 byte for byte, then
  compiles and runs `01_hello`. The gate runs natively on Intel and through
  Rosetta 2 on Apple Silicon. Failed Darwin syscalls are folded from the
  carry-flag errno to `-errno`, `clock_monotonic_ms` uses the libSystem
  function, and the stack guard still catches `stack_overflow`.
  `net_accept_wait_signal` polls the listener, a control fd and any readable
  signal handle (a Linux `signalfd`, or on Darwin a listener/pipe the caller
  feeds); raw `syscall()` is available for the services the trampoline
  translates and returns `-ENOSYS` for the rest.
  `read_dir` (`getdirentries64`/`fstatat64` relayout), `try_read_file_beneath`
  (per-component `openat` + `O_NOFOLLOW`, rejecting `..` and absolute paths),
  `args()` (`LC_MAIN` rdi/rsi), UDP and `accept4` are implemented.
- **ARM64:** the `macos-arm64` emitter covers the M2 integer/control/calls plus
  struct/array slice. `linux-arm64` and `android-arm64` reuse the AArch64
  translator with the Linux syscall table: the full native corpus passes under
  `qemu-aarch64`, shared objects and a dynamic Seed consumer load under QEMU,
  and `android-arm64` adds the bionic linker and 16 KiB segment alignment.
- **Android and iOS:** Android has an early validation and test-packaging
  slice: `android-arm64` and `android-x86-64` shared libraries with JNI
  exports carry private Seed arenas (`R_AARCH64_RELATIVE`/`R_X86_64_RELATIVE`)
  and run in Seed Garden's `SeedBackendActivity`; `package_android.sd` builds
  test-signed x86_64/arm64 APKs with uncompressed 16 KiB-aligned native
  libraries loaded directly from the APK (`extractNativeLibs=false`) and
  emulator install/launch/teardown gates; `package_android_aab.sd` plus
  `android_aab_gate.sd` add a test-signed dual-ABI AAB validated through
  bundletool round-trip and universal-APK emulator install/launch/teardown;
  `package_android.sd ... ndk` compiles `seedgarden_ndk.c` with the NDK Clang
  API 24 wrappers and `android_ndk_gate.sd` verifies Seed+C JNI calls,
  `__ANDROID_API__=24` and direct APK loading in `SeedNdkActivity` on x86_64
  and arm64-v8a 16 KiB AVDs; `package_android_aab.sd`/`android_aab_gate.sd`
  carry and load `libseedgardenndk.so` in the dual-ABI universal APK on both
  ABIs. Production signing/store, AAB release signing, broader NDK C
  app/runtime surface, the full library matrix and device coverage remain
  planned; iOS has simulator slices only (a Swift/UIKit host and
  `gui_backend_ios`). See [docs/PLATFORMS.md](docs/PLATFORMS.md).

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
