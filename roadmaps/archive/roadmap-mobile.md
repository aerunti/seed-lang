# Mobile roadmap — Android and iOS

Status: planned · Baseline: `0.1.5-alpha` · Depends on the ARM64 backend,
Linux arm64, Darwin/libSystem, FFI and the mobile SDKs.

The old mobile roadmap had mature Android/iOS slices on an LLVM compiler,
including an Adaptive UI gallery. The current repository has no general ARM64
backend and no Android/iOS target. This version starts from zero and treats
mobile as a product vertical slice, not a compiler-only port.

## Two products, separate evidence

1. **Seed mobile platform** — target, runtime, ABI, FFI, build/package/deploy
   for Android and iOS.
2. **Seed mobile framework** — portable application/UI services on top:
   surfaces, input, storage, networking, lifecycle, accessibility.

A compiler that emits an object is not a platform. A native binding demo is not
a framework.

## Prerequisites

| Prerequisite | Why |
|---|---|
| Working AArch64 backend | Both platforms are ARM64-first |
| Linux arm64 target | Android reuses the ELF/POSIX path |
| Darwin/Mach-O + libSystem | iOS runtime base (already a macOS slice) |
| FFI/calling convention | JNI (Android) and Objective-C/Swift (iOS) |
| `seed-libs` portable subset | text/json/fs/net with mobile adapters |
| Lifecycle and permissions model | Apps are not plain processes |
| Signing and store workflow | Release is part of support |

Until these exist, the track stays planned.

## Platform gates

### MP0 — Contract freeze

- Declare supported API levels, ABIs, device classes and evidence levels.
- Define the mobile application model: entry point, lifecycle callbacks,
  background/foreground, configuration changes, memory pressure.
- Define the FFI boundary and which Seed types may cross it.
- Define what "supported" means per level (compiler, runtime, library, app).
- Explicitly defer hot reload, a full widget catalogue and store automation.

**Exit:** reviewed contract; no code claims.

### MP1 — Native library bridge

- Build a Seed shared library for the target ABI.
- Call it from Kotlin/Java through JNI on Android and from Swift/Objective-C on
  iOS.
- Preserve ownership/cleanup across the foreign runtime; no GC in Seed.
- Typed handle boundary; no raw pointers in the public safe API.
- Sample app calls one Seed function and receives a result.

**Exit:** a real device/emulator and simulator call the library; cleanup
tests pass.

### MP2 — Android toolchain and runtime

- `aarch64-linux-android`/`x86_64-linux-android` targets with bionic.
- NDK sysroot, linker, page size (16 KiB), JNI and lifecycle.
- Minimal runtime: allocation, strings, files, clock, network, tasks.
- Gradle packaging and an APK that installs and launches.
- Emulator matrix first; one declared physical device.

**Exit:** a Seed-backed APK runs the lifecycle sample on the matrix; limits
listed.

### MP3 — iOS toolchain and runtime

- `aarch64-ios` Mach-O with libSystem; Xcode SDK and signing.
- Swift/Objective-C bridge; app bundle and lifecycle.
- Simulator first; one physical device slice after signing.
- Document the Apple-only build and release dependency.

**Exit:** a Seed-backed app runs in the simulator and on the declared device;
no Xcode-free claim for iOS.

### MP4 — Portable services

- Lifecycle, surfaces, input, storage, networking, permissions and safe areas.
- Android and iOS adapters behind one API; platform escape hatches.
- Background restrictions and privacy manifests handled explicitly.
- Deterministic cleanup on suspend/resume/terminate.

**Exit:** the same service sample runs on both platforms with documented
differences.

### MP5 — Release workflow

- Debug/release builds, signing, provisioning, archive/export, store
  validation.
- Device/emulator evidence recorded with OS, ABI and device identity.
- Crash reporting and privacy policy.
- No release claim from a simulator-only or cross-link-only result.

**Exit:** a signed artifact installs and runs on the declared device; the store
checklist is complete.

## Framework gates (after MP4)

### MF0 — Architecture

- Renderer/surface contract, input model, state, text and accessibility.
- Decide whether the framework reuses `roadmap-gui-native.md` or a smaller
  mobile-specific layer.
- No widget catalogue before text/input/accessibility correctness.

**Exit:** reviewed design and a headless prototype.

### MF1 — Graphics, input and text

- Surface, frame, touch, keyboard/IME, basic text and images.
- Lifecycle-safe resource ownership.
- Measure frame time and memory on the declared device.

**Exit:** a gallery screen runs on both platforms.

### MF2 — Layout, components, navigation, animation

- Layout constraints, safe area, scrolling, focus, navigation stack.
- Basic components and state updates.
- Reduced motion and accessibility settings.

**Exit:** a multi-screen sample works on both platforms.

### MF3 — Text, accessibility, localization

- Shaping/fallback, bidi, IME, screen-reader semantics, localization.
- Honest limits for each script.

**Exit:** accessibility actions and localized text pass on device.

### MF4 — Plugins and native services

- Typed plugin boundary for camera, files, sharing, notifications.
- Permission prompts and failure paths.
- No raw SDK handles in safe code.

**Exit:** one native service works from the sample on each platform.

### MF5 — Developer experience and production

- Templates, test runner, inspector/profiler (only if needed), CI on device or
  emulator.
- Store packaging, privacy, crash reporting and upgrade path.
- Long-run memory and lifecycle stress.

**Exit:** a non-demo app ships to a store track; limitations are documented.

## Non-goals

- A tracing GC or language changes for UI.
- Claiming mobile support from object emission.
- A full widget catalogue before core text/accessibility.
- Bypassing Gradle, Xcode, signing or store rules.
- Hot reload as a prerequisite.
- iOS support without a macOS host and Xcode.

## Risks

| Risk | Mitigation |
|---|---|
| ARM64 backend slips | MP0 stays planned; no mobile-only compiler fork |
| FFI ownership bugs | Typed handles, cleanup tests, no raw pointers in safe API |
| Emulator != device | One declared physical device per platform |
| Store/signing discovered late | MP5 is a gate, not polish |
| Framework scope explodes | MF0 freezes a small contract; reuse GUI core if possible |
