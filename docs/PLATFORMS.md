# Platform and release strategy

Status: accepted direction, 2026-11-29. This document records the target,
backend, CI and library decisions behind the macOS arm64 port and the product
targets that follow it. It is a plan, not a support claim: [REQUIREMENTS.md](../REQUIREMENTS.md)
and [BUILDING.md](../BUILDING.md) remain the authority for what works today.

## Decision summary

- Linux x86-64 stays the reference target. Windows x86-64 stays supported.
- The next native target is **macOS arm64**, followed by **macOS x86-64**.
  Android and iOS are vertical slices after desktop, not compiler-only ports.
- The compiler owns the executable writers. Seed-only programs do not invoke an
  external linker, do not need the Apple SDK and do not need Xcode.
- An external-linker mode is the escape hatch for C/static libraries and
  frameworks. It is not the default and not the release path for Seed-only code.
- The macOS desktop promise is **build without Xcode**. The iOS promise is
  **build with macOS and Xcode**; iOS is an Apple-platform product, not a
  no-Xcode claim.
- C dependencies such as SDL3 and OpenSSL are prebuilt per target into a
  versioned Seed SDK. Users do not build them and do not need the platform SDK.
- `osxcross` is not a supported build path. It requires the Apple SDK and still
  needs a macOS host for signing and notarization.
- CI uses Linux as the build farm, one macOS arm64 gate for signing and iOS, one
  macOS x86-64 gate for Intel validation, and a Windows runner for native tests
  and signing.
- `seed-libs` is the portability layer. The compiler exposes target ABI names;
  `seed-libs` consumes them and hides platform differences behind packages.
- Games use **SDL3 + SDL3_GPU**. Productivity apps use native UI or a webview.
  Do not build a general UI toolkit into the core.

## Support levels

These labels describe a whole target, not just a compiler backend.

| Level | Meaning |
|---|---|
| **Reference** | The baseline target for language, compiler and library behavior. It must keep the routine gates and library suite green; release evidence is recorded in [BUILDING.md](../BUILDING.md). Linux x86-64 is the reference target. |
| **Supported subset** | The compiler, runtime and the named areas pass their target tests, but documented gaps remain in platform services or library parity. This is a supported contract, not "complete". |
| **Native subset** | The compiler emits and runs a named language slice natively; everything outside the slice is refused. This proves the target path without claiming platform support. |
| **Host port** | The compiler host works, but the target cannot be emitted or run natively yet. |
| **Planned** | Accepted in the target order, with no implementation or support claim. |
| **Experimental** | Useful for development, with no stability or completeness claim. |

"Supported subset" must not be shortened to "complete" in release notes, the
README or a support claim. The gaps are part of the contract.

## Target matrix

The order is the implementation order, not a promise of dates. A target is
"supported" only when its compiler, runtime, libraries, installation and a real
consumer pass. A compiler that emits an image is not enough.

| Order | Target | Triple | ABI and image | Status |
|---|---|---|---|---|
| 0 | Linux x86-64 | `x86_64-linux` | SysV x86-64, ELF | **Reference** |
| 0 | Windows x86-64 | `x86_64-windows` | Win64, PE/COFF | **Supported subset (beta)** |
| 1 | macOS arm64 | `aarch64-macos` | AAPCS64, Mach-O + libSystem | **Native M1/M2 core and M3 file/task/network slice**; FFI and `seed-libs` I/O pending |
| 2 | macOS x86-64 | `x86_64-macos` | SysV Darwin, Mach-O + libSystem | **Tasks/FFI/sockets subset (M5)**: core examples, pthread tasks, file I/O, TCP loopback, libSystem bind table, lipo universal; Intel/Rosetta gate |
| 3 | Linux arm64 | `aarch64-linux` | AAPCS64, ELF | **Planned**; prerequisite for Android |
| 4 | Android arm64 | `aarch64-linux-android` | AAPCS64, ELF/bionic + JNI | **Planned**; NDK, emulator and device |
| 4 | Android x86-64 | `x86_64-linux-android` | SysV, ELF/bionic + JNI | **Planned**; emulator |
| 5 | iOS arm64 | `aarch64-ios` | AAPCS64, Mach-O + libSystem/UIKit | **Planned**; macOS + Xcode |

Current validation (2026-11-29):

- Linux x86-64: `gates-fast` 368/368 (Void Linux, kernel `7.2.15_1`,
  2026-12-10; the 2026-11-29 record was 293/293). `gates-full`
  (cold chain, R8, self-host, seedbuild) was not run on this main; do not treat
  it as validated here.
- Windows x86-64: the PowerShell gate (`tests/gates.ps1`) reports 124 successful
  cases, 1 expected refusal, 0 gaps, 0 breaks and 0 skips. The Windows path is
  PowerShell 7 only; it does not use Git Bash, MSYS2 or GNU make. Shared Seed
  libraries are available as PE DLLs: a no-`main` source with a `pub fn`
  builds an `IMAGE_FILE_DLL` with an export directory, and an executable
  imports it by name (`tests/gates/seed_shared_lib.sd`, part of `seed_gates`). The
  content-addressed store and `kind = "lib"` project packaging remain
  Linux-only.
- The `seed-libs` suite is validated on Linux x86-64. Windows has partial
  adapters and a Seed runner (`seed-libs/run-tests-windows.sd`, compiled with
  the native `seedc.exe`). macOS arm64 has
  a native gate for 11 portable packages
  (`text`, `cli`, `json`, `i18n`, `scan`, `log`, `asn1`, `bignum`, `rsa`,
  `ecdsa`, `x509`, `crypto`, `fs`, `guard`, `net`, `http`, `web`, `tls`,
  `sync`, `channel`, `task`, `markdown`, `template`, `mem`). The gates-fast
  case list runs natively through `make gates-fast-macos` (293/293), and
  `libssl.so.3`/`libcrypto.so.3` map to Homebrew OpenSSL 3 for the TLS
  adapter, which `tests/macos_arm64_tls.sh` exercises with a real handshake
  through the `http_tls.sd` client. `make gates-broad-macos` runs the
  behavior half of the broad matrix natively (truncation, intersections,
  diagnostics, parked, surface coverage) through the Mach-O backend; the
  ELF-header/x86-64-byte-pattern/self-host targets still need a native
  equivalent. The `io` package runs on macOS through `io_macos.sd`
  (`poll(2)` readiness plus `EVFILT_SIGNAL` for `signalfd`), so the 25-package
  libs gate is complete. iOS and Android are not validated.
- macOS arm64: native M1/M2 core plus the M3 vertical slice.
  `make macos-arm64-gates` builds and runs the M1 smoke test, a 42-case corpus
  (hello, fib, structs, arrays, strings, control, containers, enums,
  Result/Option, lists/maps, f64, tasks and the portable file slice), a
  filesystem gate (write/read/read_dir with getdents and fstatat), a loopback
  socket gate, a libSystem/user-dylib FFI gate and a 14-package `seed-libs`
  gate through the compiler-owned Mach-O writer and native execution. The BSD syscall translation covers write/read/open/close,
  fstat64/fstatat64, getdirentries64, mmap, poll, nanosleep, the TCP socket
  calls with `sockaddr_in` conversion, clone/futex through a serial context
  switch, and FFI through `LC_DYLD_INFO_ONLY` binds plus `LC_SYMTAB`/
  `LC_DYSYMTAB`; the raw clock syscall is routed through the same bound
  `_clock_gettime`, the portable AES path passes, and `sync`/`channel`/`task`
  run on a cooperative serial scheduler. The OpenSSL adapter still needs a
  macOS `libssl` binding. The writer reserves the
  `LC_CODE_SIGNATURE` slot and the gates sign with `codesign`.

Linux x86-64 may be called **supported (reference)**. Windows x86-64 may be
called **supported subset (beta)**. macOS arm64 is a **native subset (M2
int/control/calls/structs/arrays/strings)**, not a supported platform yet. None
is a complete platform family:
Linux ARM64 and Windows ARM64 do not exist, and Windows does not have full
`seed-libs` parity.

These are the short target names used in this document; LLVM-style aliases are an
implementation detail.

Linux arm64 is listed before Android because Android reuses the arm64 backend
and much of the Linux/POSIX runtime, even though the libc and application model
differ.

## Backend and SDK architecture

```text
source
  -> parser / checker        shared language semantics
  -> lower / LIR             shared program representation
  -> target backend          ABI, registers, instructions, stack frames
  -> image writer            ELF, PE/COFF or Mach-O
  -> executable
```

- Language semantics, the parser, the checker and the LIR stay shared.
- Each target has a descriptor for calling convention, register assignment,
  stack alignment, page size, image layout, symbol naming and runtime services.
  The existing `compiler/target.sd` and `compiler/target_windows.sd` are the
  model; a new target is a sibling descriptor plus backend, not a branch in the
  front end.
- The writers own the image format. macOS needs a **dynamic** Mach-O with
  `__PAGEZERO`, `__TEXT`, `__DATA`, `__LINKEDIT`, `LC_MAIN`,
  `LC_LOAD_DYLINKER`, `LC_LOAD_DYLIB` for `/usr/lib/libSystem.B.dylib`,
  `LC_SYMTAB`/`LC_DYSYMTAB`, dyld bind metadata and `LC_CODE_SIGNATURE`.
  A static Mach-O without libSystem is not a valid macOS application; the
  experiment in `tests/macos/` records that result.
- `--linker=external` is the documented escape hatch for C/static libraries and
  frameworks. It is the equivalent of Go's cgo path: allowed, explicit, and not
  the default for Seed-only code.
- The target SDK is versioned and prebuilt:

```text
seed-sdk/
  linux-x86_64/
  linux-aarch64/
  windows-x86_64/
  macos-arm64/
  macos-x86_64/
  android-arm64/
  android-x86_64/
  ios-arm64/
```

Each SDK directory contains the runtime, target metadata, system stubs and the
prebuilt C libraries that target needs. macOS desktop SDKs can carry a prebuilt
SDL3 built once on the Mac mini; users on Linux do not need Xcode to link
against it.

## CI/CD topology

The build farm and the signing gates are deliberately separate. Linux builds
most artifacts; macOS validates and signs Apple artifacts.

| Machine | Role | Notes |
|---|---|---|
| Linux runner | Build farm for Linux, Windows, macOS and Android | Cross-compiles; runs Linux tests; QEMU for Linux arm64; Wine for Windows smoke tests |
| Mac mini arm64 | macOS arm64 tests, iOS, universal binary, signing, notarization | Primary Apple gate; self-hosted release runner |
| MacBook Intel | macOS x86-64 tests and Intel GPU validation | Verify it can run the current Xcode before using it for iOS release |
| Windows runner | Native Windows tests, Direct3D/GPU smoke tests, Authenticode | Wine is not a substitute for a real Windows test |
| Mobile devices | Android and iOS real-device smoke tests | Emulator/simulator does not validate GPU, input or lifecycle |

```text
pull request
  -> hosted runners, no secrets
     -> Linux: cross-build everything that can be built
     -> macOS: fast native build and tests
     -> Windows: fast native build and tests

release tag
  -> Linux build farm
     -> linux-x86_64, linux-aarch64
     -> windows-x86_64            unsigned
     -> macos-arm64, macos-x86_64 unsigned
     -> android-arm64, android-x86_64
  -> MacBook Intel
     -> native macOS x86-64 tests and Intel GPU checks
  -> Mac mini
     -> native macOS arm64 tests
     -> lipo universal binary
     -> codesign, notarytool, stapler, spctl
     -> iOS xcodebuild, .ipa, TestFlight
  -> Windows runner
     -> native tests and Authenticode
  -> release job
     -> checksums, SBOM, provenance, publish
```

Rules:

- Self-hosted runners only for trusted branches and tags. Fork pull requests use
  hosted runners.
- Signing secrets live only in the signing job. Build jobs never receive them.
- Unsigned artifacts move between jobs; signing is a separate, auditable step.
- Fail a release when any declared target misses its compile, native smoke test
  or package check. Do not call a target supported from a compiler-only test.

## Signing and distribution

| Platform | Development | Distribution |
|---|---|---|
| macOS | Ad-hoc signature emitted by the writer/linker | Developer ID Application, hardened runtime, `notarytool`, `stapler`, `spctl` |
| Windows | Unsigned build | Authenticode: free OSS via SignPath Foundation (publisher "SignPath Foundation"), or Azure Trusted Signing / EV for the project's own identity |
| Linux | Checksums | GPG signatures and repository metadata |
| Android | Debug keystore | Upload key, Play App Signing, `apksigner`/`zipalign` |
| iOS | Development certificate | Apple Distribution certificate, provisioning profile, TestFlight/App Store |

Notarization is an Apple service and requires an Apple Developer account. The
standard toolchain is macOS. A third-party tool such as `rcodesign` can submit
from Linux, but the supported release path in this project uses the Mac mini,
`notarytool`, `stapler` and `spctl`.

For the Windows certificate, including the free open-source route through
SignPath Foundation and its eligibility/applications checklist, see
[CODE_SIGNING.md](CODE_SIGNING.md).

## Applications, games and mobile

| Product | Stack | Packaging |
|---|---|---|
| Desktop game | SDL3 + SDL3_GPU (Metal, Vulkan, D3D12), `cimgui` for tools | `.app`/DMG, `.exe`/installer, AppImage/tar |
| Desktop app | Seed core + native UI (AppKit, Win32/WinUI, GTK) or a webview | Platform-native bundle |
| Android game | SDL3 + SDL3_GPU/Vulkan, NDK, JNI | APK/AAB |
| Android app | Native UI or webview, Seed core through JNI | APK/AAB |
| iOS game | SDL3 + Metal, Xcode | `.app`/`.ipa`, App Store |
| iOS app | UIKit/SwiftUI or webview, Seed core through an Objective-C bridge | `.app`/`.ipa`, App Store |

Practical notes:

- SDL3_GPU on Android is Vulkan. For old devices without Vulkan, plan a GLES
  fallback or evaluate `bgfx`, which covers GL/D3D11/Vulkan/Metal.
- Compile shaders per backend with `SDL_shadercross`; use KTX2/BasisU textures
  and transcode to ASTC/ETC2 for mobile and BC7 for desktop.
- A desktop app is not a game. Do not force SDL3 to provide menus, widgets,
  accessibility and native dialogs.
- Mobile is a product slice, not a new triple only: app lifecycle, permissions,
  safe areas, store rules, privacy manifests and signing all need owners.

## `seed-libs` boundary

`seed-lang` and `seed-libs` have different jobs:

| Layer | Owns |
|---|---|
| `seed-lang` | Language, parser, checker, LIR, backends, image writers, runtime primitives, target ABI names, target SDK build, compiler gates |
| `seed-libs` | Portable packages, OS adapters, protocols, crypto, CLI, filesystem, HTTP/TLS and their tests |

Rules:

- `seed-libs` must not add language names. Target names stay in
  `spec/target-abi.txt` and are consumed by libraries.
- A platform backend belongs in `seed-lang` when it is a compiler or runtime
  primitive. It belongs in `seed-libs` when it is a general-purpose package
  built on those primitives.
- A target is supported only when the compiler, runtime, relevant `seed-libs`
  packages, installation and a real consumer pass. `seedc` emitting an image is
  not support.
- Platform-specific packages must expose a portable API and a documented
  fallback or refusal. They must not leak Linux errno values or syscall numbers
  into the language surface.

Current `seed-libs` portability, in implementation order:

| Package group | Today | macOS | Android | iOS |
|---|---|---|---|---|
| `text`, `cli`, `json`, `scan`, `log`, `asn1`, `bignum`, `rsa`, `ecdsa`, `x509` | Portable Seed | Expected portable | Expected portable | Expected portable |
| `fs` | POSIX text I/O | Path/stat/errno mapping | Scoped storage and app sandbox | App sandbox and document picker |
| `crypto` | Seed + x86 intrinsics with fallback | arm64 crypto/NEON or scalar fallback | arm64 or scalar fallback | arm64 or scalar fallback |
| `mem` | Linux runtime constants | Re-derive from Mach-O runtime | Re-derive from Android runtime | Re-derive from iOS runtime |
| `net` | Linux sockets and errno | libSystem sockets and Darwin errno | bionic sockets and JNI lifecycle | libSystem sockets and sandbox |
| `io` | epoll/eventfd/timerfd | poll(2) + kqueue EVFILT_SIGNAL (`io_macos.sd`) | epoll is available; adapt lifecycle | **done**: `poll` readiness, `EVFILT_SIGNAL` signalfd |
| `sync`, `channel`, `task` | Linux futex and shared page | pthread/condvar or ulock backend | pthread backend | pthread backend |
| `http`, `web` | Linux `openat2`, `signalfd` | Replace with libSystem equivalents | Replace with Android equivalents | Replace with iOS equivalents |
| `tls` | OpenSSL 3 `libssl.so.3` | OpenSSL dylib or Security.framework | NDK OpenSSL or platform TLS | Security.framework or bundled OpenSSL |

`io`, `sync`, `channel`, `task`, `http` and `tls` are the expensive part of a
new platform, not the compiler smoke test. They should be ported as a vertical
slice with their tests, not stubbed to make the target look green.

## Sequencing

1. **macOS arm64 core (M1/M2).** Done: target descriptor, dynamic Mach-O
   writer, `main`/`print`/`exit`, reserved signature slot, the
   `macos-arm64-smoke` gate and the 42-case native corpus (int/control/calls/
   recursion, structs, fixed arrays with bounds panic, strings, containers,
   f64). Shared Seed dylibs are also in: a no-`main` source with a `pub fn`
   builds an `MH_DYLIB` (`LC_ID_DYLIB`, export trie, dyld bind) and an
   executable calls it through `extern fn ... from "libNAME.dylib"`; the
   `macos-arm64-shared` gate builds, signs, links and runs the pair.
2. **macOS runtime (M3).** Done: files, arena growth, cooperative tasks, FFI
   (libSystem, user dylibs, OpenSSL 3) and the network subset, exercised by
   `make macos-arm64-gates`.
3. **macOS gates and x86-64 (M4/M5).** M4 is done for the arm64 target:
   `gates-fast-macos` (293/293), the native smoke/corpus/fs/net/ffi/tls gates
   and the 25-package seed-libs gate, plus the behavior half of
   `gates-broad-macos`. M5 now emits its own x86-64 Mach-O for the core
   subset plus pthread tasks, files, TCP sockets and libSystem FFI: `make
   macos-x86-64-smoke` runs hello, ints/control/calls, structs, arrays,
   buffers, strings, the spawn/join examples, a `write_file`/`read_file`
   round-trip, a server/client loopback pair, an `abs` extern and a
   spawn+FFI task filled by the in-writer `LC_DYLD_INFO_ONLY` bind table,
   natively on Intel or through Rosetta 2, with an in-writer signature; on
   Apple Silicon it also combines both slices into signed `lipo` universal
   hello, spawn, file and socket programs. The shared 293-case corpus runs
   through `make macos-x86-64-corpus` (293 pass, no skips), plus args(),
   read_dir(), UDP and accept4 cases; the arena grows past 64 MiB through
   Darwin `mmap`, and `make macos-x86-64-selfhost` proves a byte-identical
   gen2/gen3 fixed point. `try_read_file_beneath` is contained with
   per-component `openat(O_NOFOLLOW)` and raw `syscall()` routes through the
   same trampoline for the translated services, and `net_accept_wait_signal`
   polls any readable signal handle (Darwin: a listener/pipe). The
   ELF/`otool`/`nm` targets remain.
4. **Desktop apps and games.** SDL3 + SDL3_GPU, packaging, signing,
   notarization, asset pipeline.
5. **Android.** arm64/x86-64 ELF, NDK, JNI, APK/AAB, device tests.
6. **iOS.** Mach-O/Darwin, Metal, Xcode, `.app`/`.ipa`, TestFlight.
7. **Operations.** Stores, updates, crash reporting, privacy, accessibility,
   localization and long-term SDK maintenance.

## Open decisions

- Minimum macOS version. macOS 13 keeps Metal 3 and most Intel machines;
  macOS 12 broadens the Intel base at the cost of newer APIs.
- Intel macOS lifetime. macOS 26 is the last Apple release with Intel support;
  keep x86-64 as compatibility, not as a growth platform.
- SDL3_GPU versus bgfx for the game renderer, especially on old GPUs and
  Android devices without Vulkan.
- Native UI versus webview for desktop productivity apps.
- OpenSSL versus platform TLS on macOS and iOS.
- Where game and graphics packages live: `seed-libs` only if they are general
  purpose; otherwise a separate package or repository with its own consumers.
- Ownership of the Apple Developer account, Windows signing identity and
  Android upload key.

## Non-goals

- A static Mach-O without libSystem. macOS does not run it.
- Declaring macOS support from `seed0` or a cross-compiler that emits ELF.
- Using Rosetta, a Linux VM or `osxcross` as evidence of a native port.
- Requiring Xcode for Seed-only macOS desktop builds.
- Building a general UI toolkit or game engine into the language core.
