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
| 1 | macOS arm64 | `aarch64-macos` | AAPCS64, Mach-O + libSystem | **Supported subset**: full 372-case native corpus, broad behavior gates, 64/68 libs, multi-dylib FFI, shared dylibs, self-host fixed point; cooperative tasks (no parallel speedup), ad-hoc signing |
| 2 | macOS x86-64 | `x86_64-macos` | SysV Darwin, Mach-O + libSystem | **Supported subset (compatibility)**: same corpus/gates/libs (60/68) as arm64 through the x86-64 Mach-O writer with pthread tasks and multi-dylib FFI; Intel support ends with macOS 26, so this target is maintained, not grown |
| 3 | Linux arm64 | `aarch64-linux` | AAPCS64, ELF | **First slice** (`seedc ... linux-arm64`): static ELF and dynamic executable/shared-object writers through the arm64 translator; the full 372-case native corpus passes under `qemu-aarch64`; shared objects expose `.dynstr/.dynamic` and SysV hash, and a Seed consumer calling an exported `.so` function runs under `qemu-aarch64`; production packaging and the broader library matrix remain open |
| 4 | Android arm64 | `aarch64-linux-android` | AAPCS64, ELF/bionic + JNI | **Early validation slice**: `android-arm64` mode reuses the `linux-arm64` backend with the bionic `/system/bin/linker64` interpreter and 16 KiB segment alignment; a scalar JNI shared library and the Seed Garden activity run on Android 16 arm64 emulators (4 KiB and 16 KiB pages); `seed-apps/seed-garden/tools/package_android.sd` builds/verifies x86_64 and arm64-v8a test-signed APKs with uncompressed 16 KiB-aligned native libraries loaded directly from the APK (`extractNativeLibs=false`, `zipalign -c -P 16 4`), with an emulator install/launch/teardown gate on x86_64, arm64 4 KiB and arm64 16 KiB AVDs, and `package_android_aab.sd`/`android_aab_gate.sd` build/test-sign a dual-ABI AAB validated through bundletool plus universal-APK emulator install/launch/teardown on x86_64 and arm64 16 KiB (both carrying NDK C/JNI `libseedgardenndk.so`); `package_android.sd ... ndk` compiles the NDK C/JNI library (`libseedgardenndk.so`, API 24, 16 KiB pages) and `android_ndk_gate.sd` verifies Seed+C JNI calls and direct APK loading in `SeedNdkActivity` on x86_64 and arm64 16 KiB; `gui_backend_android` + `android_garden_gate.sd` render Seed Garden through the shared `gui_core` tree in a standalone Android ELF with host-equal PPM (`image=174162038`) on both arm64 AVDs; arm64 and x86-64 shared ELFs carry a private Seed arena with `R_AARCH64_RELATIVE`/`R_X86_64_RELATIVE` relocations, their JNI export prologues publish real stack floors (`android_arm64_stack_floor_gate.sd`/`android_x64_stack_floor_gate.sd`, panic `status=1`), and `libseedgardengui.so`/`SeedBackendActivity` render the same tree inside an installed APK Activity (`android_backend_activity_gate.sd`, `checksum=174162038`, real tap `touches=1 frame_target=1002`, both arm64 4 KiB/16 KiB AVDs and x86_64 `seed-avd`; `direct_apk_load=1`); production signing/store, AAB release signing, broader NDK C app surface and the full library matrix remain planned |
| 4 | Android x86-64 | `x86_64-linux-android` | SysV, ELF/bionic + JNI | **Early validation slice**: `android-x86-64` shared mode adds a private 64 MiB Seed arena with `R_X86_64_RELATIVE` relocations (heap/desk/string/buffer slots), RIP-relative desk/floor loads because ART owns `%gs`, and export-prologue stack-floor publication (`android_x64_stack_floor_gate.sd`, panic `status=1`); the legacy scalar `libseedgarden.so`/`MainActivity` runs on Android 16 x86_64 emulators, `package_android.sd` builds/verifies test-signed x86_64 and arm64-v8a APKs with uncompressed 16 KiB-aligned native libraries loaded directly from the APK (`extractNativeLibs=false`, `direct_apk_load=1`), its optional `ndk` mode compiles `libseedgardenndk.so` with NDK r30 API 24 and `android_ndk_gate.sd` verifies Seed+C JNI calls in `SeedNdkActivity` on x86_64 and `seed-avd-arm64-16k` (`direct_apk_load=1`, `ndk_c=42 api=24`), and `libseedgardengui.so`/`SeedBackendActivity` render the shared `gui_core` tree in an installed x86_64 APK (`android_backend_activity_gate.sd`, `seed-avd`, page_size=4096, `checksum=174162038`, real tap `touches=1 frame_target=1002`); production signing/store, AAB release signing, broader NDK C app surface and physical-device gates remain planned |
| 5 | iOS arm64 | `aarch64-ios` | AAPCS64, Mach-O + libSystem/UIKit | **Early simulator slice**: Xcode 27.3 / iOS 26.5 simulator (`macmini`); `ios-simulator-arm64` Mach-O platform 7 executable (`sum=55`, file I/O), `shared-ios-simulator-arm64` dylibs with rebase/heap/string/List/file support and a per-export C ABI trampoline, scalar Swift host (`add=42 mul=42 reopen=42 missing=0`), and the real Seed Garden core + `gui_core` rendering a 96×112 frame into a Swift-owned RGBA buffer / `CGImage` (`checksum=174162038`, `CGImage` 96×112, lifecycle destroyed, metrics `1060x2224/class0/cols1/gutter21`, persisted state `4/7/42/1`, reopen/negative checks). Pure-Seed `tools/ios_xcframework.sd` produces a deterministic simulator XCFramework (`identifier=ios-arm64-simulator`, SHA-256 `b90f6bcd...`) and stages the slice into the app; a minimal `UIApplicationSceneManifest`/`SceneDelegate` `SeedGarden.app` installs/launches, loads the staged XCFramework dylib (`source=Frameworks`), shows the frame in a `UIImageView` (screenshot verified for all six tile colors/text/background), forwards real scene active/resign/background/foreground callbacks through shared `gui_mobile` lifecycle (`sceneDidBecomeActive`/`sceneWillResignActive`/`sceneDidEnterBackground`/`sceneWillEnterForeground`), maps real safe areas/scale into `GuiLifecycle` + adaptive tokens and persists a typed `GuiStateStore` snapshot across terminate/relaunch. A bounded fail-closed `GuiPermissions` model (`seed-permission-v1`, request/sync/limited checks) is persisted through dylib path-pointer exports and synced with real `CNContactStore.authorizationStatus(for: .contacts)` across `simctl privacy reset/grant/revoke` (`notDetermined → authorized → denied → reset`); malformed snapshots fail closed. A first UIKit accessibility backend maps the shared `GuiState` to native `UILabel`/`UIButton`/`UITextField` views plus `UIScrollView` list rows, `UISegmentedControl` tabs and a `UISwitch` platform view with `UIAccessibilityTraits`/labels/values (`seed_garden_uikit_tree/action/ime`); the simulator self-check logs state transitions `1027` checked (`traits=button,selected`), `513` disabled (`button,notEnabled`), `139` masked password `******`, `99` selected list/tablist (`offsetY=16 contentH=98 rows=3`, `segments=3 selectedIndex=1`), platform `Off↔On`, `15` focused text, edit commit event `4` and IME `çã` commit 4 bytes, with native controls verified in the screenshot and no password in logs. `gui_backend_ios` + `ios_garden_backend_gate.sd` also render Seed Garden through the shared `gui_core` tree in a standalone simulator ELF with safe-area `96x96` and host-equal PPM (`image=174162038`, `host_equal=1`), and the Swift/UIKit/CoreGraphics host gate (`ios_garden_uikit_gate.sd`) renders it in a real `SeedGardenBackendView: UIView` inside an installed `SeedGarden.app` on `Seed iOS Test` (`hosted=1`, `checksum=174162038`, tap `target=1002`, screenshot `ok`, terminate/uninstall/shutdown). Device XCFramework slice, full Xcode project/asset staging, permission prompts/device services, real VoiceOver speech/focus traversal and full keyboard/IME/backend widget coverage, device target/signing and store validation remain open |

Current validation (2026-12-16, local lab hosts; see the parity matrix below):

- Linux x86-64 (reference): `gates-fast` green (`test-native: pass=372`),
  `gates-broad` and `gates-full` exit 0 locally. `seed-libs` suite:
  102 pass / 0 fail / 0 skip.
- Windows x86-64: `seed_gates --skip-diff --skip-corpus --skip-http-signal`
  PASS and `seed-libs` runner 44 pass / 0 fail / 7 skip (missing DLLs and
  platform-limited experimental packages; the full PE corpus/diff is not part
  of the lab fast run yet). Shared Seed libraries ship as PE DLLs; the
  content-addressed store and `kind = "lib"` project packaging remain
  Linux-only.
- macOS arm64: `gates-fast-macos` PASS (the same 372-case `test-native`
  list through `SEED_TEST_TARGET=macos-arm64`, plus surface-exists).
  `gates-broad-macos`: 15 pass / 0 fail with 4 named skips
  (task-arena, task-allocator, tasks-threads, parallel-for).
  `seed-libs` through `macos-arm64-libs`: 64 pass / 0 fail / 4 skip
  (libpq-dependent packages: the host has no libpq). Tasks run on the
  cooperative serial scheduler: semantics match Linux, parallel speedup
  does not exist yet and is not claimed.
- macOS x86-64 (Intel): `macos-x86-64-smoke`, `macos-x86-64-shared` and
  `macos-x86-64-selfhost` PASS natively on the Intel MacBook; the full
  `macos-x86-64-gates` corpus did not finish inside the lab timeout because
  the stage-0 corpus path is slow on that host. `seed-libs` through
  `macos-x86-64-libs`: 60 pass / 0 fail / 8 skip natively; skips are packages
  whose declared `system_requires` library is absent or has no x86-64 slice
  on the host. The x86-64 writer loads extra dylibs (`libssl.so.3`,
  `libcrypto.so.3`, `libsqlite3.so.0`, `libpq.so.5`, libsodium) as additional
  `LC_LOAD_DYLIB` ordinals like the arm64 writer; `shared-macos-x86-64`
  emits an `MH_DYLIB` with an export trie at a fixed non-PIE base (the walker
  is not PIC yet).

### Linux parity matrix (macOS)

Parity here means: the same behavior gate or package test passes through
the Mach-O backend on that architecture. Gates that inspect the Linux
ELF itself cannot be ported literally; they are listed as N/A with the
reason, and a Mach-O equivalent is future work, not a silent skip.

| Linux gate / suite | macos-arm64 | macos-x86-64 | Notes |
|---|---|---|---|
| `gates-fast` (test-native 372, surface-exists) | PASS | PASS | `gates-fast-macos[-x86-64]`; x86-64 corpus tool wraps the same list |
| `gates-broad` behavior set | PASS (15 gates, 0 fail) | PASS (16 gates, 0 fail) | truncation, intersections, http-adoption, diagnostics, parked, limits, frameless, llm-refs, control-native, fuzz-native, seedc-net, seedc-alloc, seed-deps, surface-coverage, beginner-kit (+ task-arena on x86-64) |
| `tasks-threads`, `parallel-for` | SKIP (named) | SKIP (named, this host) | speedup assertions: cooperative on arm64; the runner gates them on `hw.physicalcpu > 2` — the 2-core MacBook measures split == base, so they skip by name there and run on bigger Intel machines |
| `task-arena` | SKIP (named) | PASS | asserts pthread interleaving order; cooperative arm64 runs the spawned task first (same values, different order) |
| `task-allocator` | SKIP (named) | SKIP (named) | expectations calibrated to Linux allocator geometry; recalibration pending on both macOS targets |
| `arena-reclaim` | N/A | N/A | ELF write tracer (ptrace + `elf.h`) |
| `runtime-limits` | N/A | N/A | Linux ptrace tracer |
| `mutation`, `seed0-diff` | N/A | N/A | compares ELF bytes/shas against goldens |
| `seedc-io` | N/A | N/A | seccomp fault-injection wrapper (`linux/filter.h`) |
| `ffi` (ELF .so build) | N/A | N/A | `macos-*-ffi` gates are the Mach-O equivalent |
| `symbols`, `install-check`, `codegen-*` | N/A | N/A | ELF header / `readelf` / byte-pattern checks |
| `gates-full` cold chain + self-host | PASS (fixed point) | PASS (fixed point) | `macos-*-selfhost`; corpus through the chain via seed0 |
| `seed-build` store/cache gates | PASS via seed-deps | PASS via seed-deps | content-addressed store behavior is portable |
| `make libs` (68 packages) | 64/0/4 | 60/0/8 | SKIPs are declared `system_requires` absent on the host (named, never dyld failures) |
| shared library | PASS (`MH_DYLIB`) | PASS (`MH_DYLIB`, fixed base) | `shared-macos-arm64` / `shared-macos-x86-64` |

Not parity, by platform design: Linux syscall numbers and mechanisms
(`futex`, `clone`, `epoll`, `eventfd`, `openat2`, `signalfd`) exist on
Darwin only as semantic translations (1 ms slice polling, pipe-backed
eventfd, `poll`/`kqueue`, per-component `openat`); the arm64 scheduler
is cooperative where Linux and Intel-macOS run real pthreads; and
distribution signing is ad-hoc on both macOS targets (no Developer ID
notarization). Intel macOS is a compatibility target: macOS 26 is the
last release with Intel support, so x86-64 parity is maintained as
"does not rot", not grown.

Linux x86-64 may be called **supported (reference)**. Windows x86-64 may
be called **supported subset (beta)**. macOS arm64 and macOS x86-64 may
be called **supported subsets** with the gaps in the parity matrix above
(cooperative scheduling on arm64, ELF-only gates with no Mach-O
equivalent yet, ad-hoc signing). None is a complete platform family:
Linux ARM64 and Windows ARM64 do not exist, and Windows does not have
full `seed-libs` parity.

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
| Android | Test keystore (`package_android.sd`) | Upload key, Play App Signing, `apksigner`/`zipalign` |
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
| Desktop app | Seed core + portable GUI framework (`seed-libs/gui_core` + `gui_platform`; `roadmap-gui-native.md`) or a webview | Platform-native bundle |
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
- The conditional product tracks are in [../roadmaps/README.md](../roadmaps/README.md).
  Sprout is the named consumer for the portable GUI core (`seed-libs/gui_core`
  has a headless test; `seed-libs/gui_platform` has Linux X11 and macOS AppKit
  implementations validated by Sprout's fixture gates; Windows still uses the
  native Win32 adapter behind the same public wrappers, and its backend
  promotion remains open); Seed Garden is the named consumer for games and
  mobile, starting with its headless rules core before any backend is claimed.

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
   `gates-fast-macos` (370/370), the native smoke/corpus/fs/net/ffi/tls gates
   and the 25-package seed-libs gate, plus the behavior half of
   `gates-broad-macos`. M5 now emits its own x86-64 Mach-O for the core
   subset plus pthread tasks, files, TCP sockets and libSystem FFI: `make
   macos-x86-64-smoke` runs hello, ints/control/calls, structs, arrays,
   buffers, strings, the spawn/join examples, a `write_file`/`read_file`
   round-trip, a server/client loopback pair, an `abs` extern and a
   spawn+FFI task filled by the in-writer `LC_DYLD_INFO_ONLY` bind table,
   natively on Intel or through Rosetta 2, with an in-writer signature; on
   Apple Silicon it also combines both slices into signed `lipo` universal
   hello, spawn, file and socket programs. The shared 370-case corpus runs
   through `make macos-x86-64-corpus` (370 pass, no skips), plus args(),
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
