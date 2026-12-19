# iOS roadmap

Status: planned · Baseline: `0.1.8-alpha` · Consumer: `../../seed-apps/seed-garden` (after Xcode) · Depends on macOS arm64, Darwin/libSystem, the AArch64 backend and Xcode.

The iOS promise is macOS plus Xcode, not "build without Xcode". macOS desktop
must keep building without Xcode; this slice does not change that.

## Foundation already present

macOS arm64 and x86-64 emit Mach-O and run a supported subset; the Darwin
runtime, FFI and explicit targets exist. Missing: the AArch64 backend for device
artifacts, an iOS runtime profile, a Swift/Objective-C bridge, simulator runner,
signing and the `gui_backend_ios` surface.

## Evidence policy

LLVM → object → archive → linked → simulator → device build → device run →
archive/export → store validated → production supported. Higher levels include
prerequisites but are never inferred from lower ones. Simulator success is not
a device claim.

## Gates

### IOS0 — Host baseline

- Record Xcode and SDK versions from the actual host; never guess from macOS version.

**Exit:** a baseline with the installed toolchain and its exact versions.

### IOS1 — Targets and toolchain

- `ios-arm64` and `ios-simulator-arm64`; distinct `.sdi` identities and cache
  keys; correct triple and data layout.

**Exit:** LLVM/object/archive evidence for both targets.

### IOS2 — Runtime profile

- Darwin-derived iOS profile with bounded files, clocks, entropy, allocation
  and scheduling; no macOS-only APIs leaking in.

**Exit:** a linked library runs a counter fixture on the simulator.

### IOS3 — C/Objective-C/Swift bridge

- Owned byte and lifecycle crossing; cancel/re-entry/teardown tests.

**Exit:** the same Seed library runs from a Swift host with negative cases.

### IOS4 — Xcode host and XCFramework

- Simulator runner, XCFramework generation, deterministic asset staging.

**Exit:** a declared simulator gate passes repeatedly.

### IOS5 — Seed-owned lifecycle and services

- Scene lifecycle, safe areas, density, persistence, permissions behind the
  frozen `seed_runtime_*` contract from `roadmap-mobile.md` MP0.

**Exit:** Seed Garden's core receives lifecycle events on the simulator.

### IOS6 — Adaptive UI backend

- `gui_backend_ios` maps the shared `gui_core` tree to UIKit/CoreGraphics with
  VoiceOver semantics. It must not fork the framework model.
- Depends on `roadmap-gui-native.md` UI1–UI4 and mobile MP4.

**Exit:** Seed Garden renders through the same tree as desktop.

### IOS7 — Production workflow

- Device build, signing, archive/export and store validation with user-supplied
  credentials; documented privacy and permission manifests.

**Exit:** a signed artifact installs and tears down on a declared device.

## Non-goals

- iOS support without Xcode.
- A second UI framework for iOS.
- Store claims from simulator evidence.

## Risks

| Risk | Mitigation |
|---|---|
| Toolchain guessing | IOS0 records the real installed versions |
| Device/simulator conflation | Explicit evidence ladder |
| Framework fork | IOS6 is a backend only, gated on UI1–UI4 |
