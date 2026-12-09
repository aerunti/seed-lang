# iOS roadmap

Status: planned · Baseline: `0.1.5-alpha` · Depends on the macOS arm64 slice,
Darwin/libSystem, the AArch64 backend and Xcode.

The old iOS roadmap assumed an LLVM compiler with a generated C/Swift binding,
XCFramework, lifecycle services and an Adaptive UI backend. This version starts
from the current repository: there is no iOS target, no Objective-C/Swift
bridge and no general AArch64 backend. iOS is a product vertical slice after
macOS desktop, not a compiler-only port.

## Goal

Let a Seed library participate safely in a normal iOS application and, later,
let a Seed-owned app bundle run on a simulator and a declared device. The iOS
promise is **macOS plus Xcode**, not "build without Xcode".

## Non-goals

- A no-Xcode iOS build.
- Bypassing Apple signing, provisioning, entitlements or App Store rules.
- A full SwiftUI/UIKit replacement in the first slice.
- Android parity work (see `roadmap-mobile.md`).
- Claiming device support from a simulator or cross-link only.

## Current foundation

- `macos-arm64` emits a dynamic Mach-O slice for a named integer/control/
  calls/structs/arrays/strings subset; `macos-x86-64` has a larger slice.
- The compiler owns the Mach-O writer and ad-hoc signature slot.
- FFI to libSystem and user dylibs exists on the macOS slices.
- `seed-libs` has a macOS test set, but iOS adapters do not exist.
- No Xcode project generation, bundle layout, entitlement or signing flow.

## Gates

### IOS0 — Host and Darwin baseline

- Freeze the macOS host, Xcode/SDK versions and the device/simulator matrix.
- Record the current Mach-O arm64 evidence and the unsupported surface.
- Define the iOS target triple and minimum deployment version.
- Decide the app model: Seed library called from Swift first; Seed-owned entry
  point later.

**Exit:** the contract and host record exist; the current macOS gates still
pass.

### IOS1 — Target registration and Apple toolchain

- Add `aarch64-ios` to the target descriptors and image writer.
- Emit a dynamic Mach-O with libSystem and the correct platform/min-version
  load commands.
- Use Xcode clang/ld or the compiler-owned writer with a documented SDK
  boundary; `osxcross` is not the supported path.
- Reject unsupported syscalls and services by target.

**Exit:** hello and the core subset compile and link for the simulator; a real
launch is not claimed yet.

### IOS2 — Minimal runtime

- Allocation, strings, files in the app sandbox, clock, entropy and basic
  networking.
- Startup/entry and teardown; no process spawning, `fork`, raw syscall or
  dynamic loading beyond Apple rules.
- Bounds/traps map to a defined abort behavior.
- Signing is part of the run path.

**Exit:** a simulator app prints, reads a bundled asset, writes a sandbox file
and exits; unsupported services are refused at check time.

### IOS3 — C, Objective-C and Swift bridge

- Typed C ABI shim for Swift/Objective-C; ownership and cleanup across ARC.
- Handles are nominal owners; no GC, no raw pointers in the safe API.
- Callbacks use a documented C function-pointer bridge or a message queue;
  no closures.
- Build an XCFramework for simulator/device slices.

**Exit:** a Swift app calls a Seed library, receives a result and releases it
without leaks; simulator and device slices build.

### IOS4 — Xcode host, simulator and app bundle

- Xcode project/workspace integration: build phase, framework embedding,
  Info.plist, entitlements, assets.
- Simulator run matrix and one physical-device slice.
- Archive/export, signing and provisioning documented.
- No store claim yet.

**Exit:** a signed app runs on the simulator and the declared device; archive
export succeeds.

### IOS5 — Seed-owned lifecycle and services

- App entry, launch/activate/background/terminate, memory warning, rotation.
- File/storage locations, network permissions, safe areas, privacy strings.
- Deterministic cleanup on suspend/terminate.

**Exit:** a lifecycle stress test passes on simulator and device; resources
return to baseline.

### IOS6 — UI slice

Only after `roadmap-gui-native.md` or the mobile framework has a headless core.

- One screen with text, input, list and navigation.
- Accessibility labels/actions; IME; localization.
- Native escape hatch for a platform view or service.
- Measure frame time and memory on the declared device.

**Exit:** the slice runs on simulator and device with accessibility checks.

### IOS7 — Production workflow

- Signing identities, provisioning profiles, App Store Connect/TestFlight.
- Privacy manifest, crash reporting, versioning and upgrade behavior.
- Device matrix beyond the first slice; performance/thermal evidence.
- Independent review of the security and data-handling claims.

**Exit:** a non-demo app ships to TestFlight; the release note lists supported
devices and limitations.

## Evidence policy

- Simulator execution is a platform milestone, not device support.
- Cross-link or object emission is not execution.
- Every claim records host, Xcode/SDK, device/OS, target and command.
- A failed or skipped row is explicit; no silent substitution.

## Risks

| Risk | Mitigation |
|---|---|
| AArch64 backend incomplete | IOS0 stays after the backend; no iOS-only fork |
| Swift/ARC ownership mismatch | Typed handles and leak tests in IOS3 |
| Signing/store discovered late | IOS7 is a gate; device slice in IOS4 |
| Framework scope explodes | IOS6 reuses a headless UI core, one screen |
| Apple tooling drift | Pin Xcode/SDK and record the host |
| Physical device unavailable | Declare the slice; do not call simulator a device |
