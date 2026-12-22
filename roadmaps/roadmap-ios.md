# iOS roadmap

Status: simulator executable, shared dylib/Swift bridge, Seed Garden frame + UIScene/services + simulator XCFramework + expanded UIKit backend + `gui_backend_ios` pure-model gate + Swift/UIKit/CoreGraphics host gate slices delivered · Baseline: `0.1.8-alpha` · Consumer: `../../seed-apps/seed-garden` (after Xcode) · Depends on macOS arm64, Darwin/libSystem, the AArch64 backend and Xcode.

Delivered slices (2026-12-19) on the arm64 `macmini`:
- **IOS0 baseline:** Xcode 27.3 (27C47), iPhoneSimulator SDK 27.3,
  installed simulator runtime iOS 26.5 (23F77), device `Seed iOS Test`
  (booted via `xcrun simctl bootstatus ... -b`).
- **IOS1 (executable slice):** `seedc ... ios-simulator-arm64` reuses the
  Darwin arm64 writer and emits a Mach-O arm64 executable with
  `LC_BUILD_VERSION` platform 7 (`IOSSIMULATOR`), minos 26.0, sdk 26.5.
  Ad-hoc `codesign -f -s -` is required before `simctl spawn` accepts it.
- **IOS2 smoke slice:** `seed-lang/tests/macos/ios_sim_smoke.sd` prints
  `ios-sim-seed sum=55` and performs file write/read/stat
  (`read=ios-file-ok stat=0`); `macos-arm64` regression still runs
  (`mac-arm64 ok`). Simulator evidence is not device evidence.
- **IOS1-shared / IOS3 shared runtime + scalar bridge:** `shared-ios-simulator-arm64`
  emits an MH_DYLIB with platform 7, a working dyld export trie and
  `LC_DYLD_INFO_ONLY` rebase entries for `__DATA` pointers (plus a fixed-base
  arena/heap in the reserved `__bss` and a GS desk slot). The export-trie
  lifetime bug was fixed by persisting bytes in a global List. Each C export
  gets a private AArch64 prologue/epilogue (callee-saved saves, AAPCS64→Seed
  arg map), while internal Seed helper returns stay ordinary returns; the
  Seed stack starts below Darwin's 128-byte syscall save area. This makes
  allocation, `List`/`Buf`, string literals and file I/O work inside a Seed
  dylib loaded by Swift. `seed-lang/tests/macos/ios_bridge_lib.sd` +
  `ios_swift_host.swift` still print `ios-swift-bridge add=42 mul=42
  reopen=42 missing=0`; a Seed `macos-arm64` consumer prints
  `mac-seed-lib 42`.
- **IOS3/IOS4/IOS5 simulator Seed Garden slice:** the real match-3 core +
  shared `gui_core` raster render a deterministic 96×112 board frame:
  `seed-apps/seed-garden/tests/ios_garden_smoke.sd` (executable) prints
  `score=900 moves=21 checksum=290078498 pixels=32270 image=174162038
  painted=66 ppm=ok`. `ios_garden_lib.sd` (shared dylib) exports the frame
  into a Swift-owned RGBA buffer plus lifecycle, rules, metrics and state
  entry points; `ios_garden_host.swift` validates `checksum=174162038`,
  8 colors, RGBA bytes, `CGImage` 96×112, shared lifecycle to `destroyed`,
  rules `900/21/16162`, metrics `1060x2224/class0/cols1/gutter21`, state
  persistence `4/7/42/1` with malformed/missing/invalid negative checks,
  reopen idempotence and missing-symbol negative:
  `ios-garden-swift-host checksum=174162038 colors=8 lifecycle=destroyed
  rules=900/21/16162 metrics=1060x2224/class0/cols1/gutter21
  state-persist=4/7/42/1 reopen=174162038 missing=0 rgba=ok cgimage=96x112`.
- **IOS5 portable mobile services slice (simulator):** `seed_garden_metrics`
  decodes packed physical safe-area insets and runs `GuiLifecycle`
  resize/insets plus `gui_style_*` adaptive tokens (`size_class`, `columns`,
  `gutter_px`); the UIKit app feeds real view bounds/scale/`safeAreaInsets`,
  producing `surface=1206x2622 density=489 insets=186,102,0,0
  safe=1206x2334 width_dp=394 class=0 cols=1 gutter=24` on both created and
  paused/resumed states. `seed_garden_state_save/load` write/read a typed
  `GuiStateStore` snapshot (`seed-state-v1`, keys `taps`, `seed`, `enabled`,
  `title`) through `gui_state_file_save/load`, crossing the Swift-owned path
  and UTF-8 text pointers; malformed/missing files and invalid lengths fail
  closed without mutating caller output. On the simulator app, deleting the
  snapshot gives `state missing rc=-1 defaults taps=0 seed=42`; after
  `simctl terminate` + relaunch it logs `state loaded count=4 taps=1 seed=42
  enabled=1 title=Seed Garden Café`, `sceneDidBecomeActive state=resumed
  taps=2 saved=4`; backgrounding Settings logs `sceneWillResignActive
  state=paused taps=2 saved=4` and `sceneDidEnterBackground state=paused`,
  returning logs `sceneWillEnterForeground state=paused` and
  `sceneDidBecomeActive state=resumed taps=3 saved=4`. The final app snapshot
  file contains `i:74617073=3`, `i:73656564=42`, `b:656e61626c6564=1`,
  `t:7469746c65=536565642047617264656e20436166c3a9`. Permissions,
  device-keychain/UserDefaults backends and other production services remain
  open.
- **IOS6 UIKit accessibility backend slice (simulator, expanded):** the shared
  `GuiState` model is mapped onto real UIKit controls. `ios_garden_lib.sd`
  exports `seed_garden_uikit_tree` (visible non-panel widgets with id, role,
  hex UTF-8 label/value, states/actions, bounds, platform flag and list/tab
  `itemshex`) and `seed_garden_uikit_action` (now `event<<16 | updated flags`)
  plus `seed_garden_uikit_ime` (model text commit / IME pre-edit commit).
  `ios_garden_host.swift` validates 9 visible widgets (panel/hidden omitted):
  states `3` button, `513` disabled, `11` textbox, `139` masked password
  (`******`, no `secret`), `99` selected list/tablist and `1` status/image;
  actions include toggle `event=1 flags=23 → states=1027 checked`, disabled
  refusal, text focus `states=15`, list wrap `Two→Three→One`, targeted
  selection (`action 8 | (index+1)<<8`), tab selection, platform switch
  `action=64` (`Off↔On`, flags `22↔278`), text commit event `4`, IME compose
  `çã` committing 4 bytes, and invalid flags/choice/tabs/capacity/widget/
  action negatives; prints
  `uikit-tree=9/checked/disabled/focus/select/tabs/platform/ime`. The app's
  `SeedGardenUIKitBackend: UIView` now builds real `UILabel`, `UIButton`,
  `UITextField` (secure password), scrollable `UIScrollView` with selectable
  row `UIButton`s, `UISegmentedControl` for tabs and a native `UISwitch`
  platform view, with mapped accessibility identifier/label/value/hint and
  traits. Its scripted self-check sends real `UIButton.sendActions`,
  `UISegmentedControl.sendActions`, `UISwitch.sendActions`,
  `UITextField.becomeFirstResponder`, text editing and IME commit:
  `uikit action widget=1002 action=activate event=1 flags=23`;
  `uikit action widget=1006 action=select event=8 flags=39`;
  `uikit scroll widget=1006 offsetY=16 contentH=98 boundsH=48`;
  `uikit action widget=1009 action=select-tab event=8 flags=103`;
  `uikit action widget=1010 action=platform event=0 flags=359`;
  `uikit a11y ... class=UIScrollView role=list label=Choice value=Three ...
  states=99 offsetY=16 contentH=98 rows=3`;
  `class=UISegmentedControl role=tablist label=Section value=Details ...
  segments=3 selectedIndex=1`; `class=UISwitch role=image label=Platform
  View value=On ... switchOn=true`; `uikit action widget=1004 action=focus
  event=0 flags=367`; `uikit edit widget=1004 text=Café olá! commitEvent=4`;
  `uikit ime widget=1004 preedit=çã commitBytes=4 flags=367`;
  `uikit edit end widget=1004 text=Café olá!` and list rows with
  `One/Two/Three` values/traits. `SECRET_LOG_HITS=0`; the 1206×2622
  screenshot contains native controls at expected positions/colors
  (`(28,41,51)` button background, `(242,242,242)` text field). Real
  VoiceOver speech/focus traversal, production keyboard/IME and
  physical-device accessibility remain open.
- **IOS5 portable permission/service model + real app API slice:**
  `gui_core` now owns a bounded fail-closed `GuiPermissions` model (up to 32
  services, names 1..64 ASCII chars, states `NOT_DETERMINED`/`DENIED`/
  `AUTHORIZED`/`LIMITED`): `gui_permission_request` accepts only
  DENIED/AUTHORIZED/LIMITED and only from NOT_DETERMINED (re-requests fail
  closed without mutating state), `gui_permission_sync` updates host truth,
  `gui_permission_check` passes only AUTHORIZED or LIMITED when the caller
  explicitly accepts limited (`accept_limited=1`), and
  `gui_permission_encode/load` uses the bounded `seed-permission-v1`
  snapshot (4096-byte cap, invalid header/service/state/duplicates/oversize
  fail closed and leave the destination unchanged). `gui_core_test.sd`
  covers request/sync/denial/limited/capacity/round-trip/malformed cases and
  prints `ok`. `ios_garden_lib.sd` exports
  `seed_garden_permission_sync/request/state/check` with persisted-file
  fail-closed behavior; `ios_garden_host.swift` validates
  `permissions=2/1` plus denied/limited/malformed/reopen cases and prints
  `... permissions=2/1 ...`. The UIScene app links real `CNContactStore`
  (`authorizationStatus(for: .contacts)`) and logs `host`/`model`/`check`
  states; on the simulator `simctl privacy reset/grant/revoke contacts`
  produced `notDetermined(0) → authorized(2) check=1 → denied(1) check=0 →
  reset notDetermined(0)` with matching `seed-permission-v1` files. A
  malformed `bad\n` file logged `model=invalid(-1) check=-1 limitedOK=-1`
  and stayed unchanged; removing it and granting contacts recovered
  `authorized(2) check=1` and canonical `contacts=2` persistence. The
  simulator did not produce `.limited` from `grant contacts-limited` (it
  reported authorized), so LIMITED is covered by the core/dylib/Swift-host
  tests and the app mapping rather than simulator TCC; permission prompts,
  additional OS services and device entitlement manifests remain open.
- **IOS4 simulator XCFramework slice:** `seed-apps/seed-garden/tools/
  ios_xcframework.sd` is a pure-Seed argv-structured tool that requires a
  validly signed dylib, runs `xcrun xcodebuild -create-xcframework` twice,
  requires byte-identical `diff -r` output, verifies `Info.plist`
  (`XCFrameworkFormatVersion`, `SupportedPlatformVariant=simulator`,
  `LibraryIdentifier=ios-arm64-simulator`), prints the slice SHA-256 and
  optionally stages the slice library into an app `Frameworks` directory.
  Evidence: `ios-xcframework: ok identifier=ios-arm64-simulator
  deterministic=1 sha256=b90f6bcd490b5ac764a1c8cc655dc0f28d52147b38bee1104afe5c545ec299d3`.
  The app bundle staged from this XCFramework carries the identical SHA-256
  and logs `launch opened=true create=0 checksum=174162038
  source=Frameworks`. The XCFramework contains the simulator arm64 slice
  (`SupportedPlatform=ios`, `SupportedPlatformVariant=simulator`); a device
  slice, full Xcode project integration and asset catalog staging remain open.
- **IOS4/IOS5 UIKit UIScene app slice:** `ios_garden_app.swift` +
  `ios_garden_info.plist` build a minimal `SeedGarden.app` with
  `UIApplicationSceneManifest`/`SceneDelegate` that loads the Seed dylib
  from the XCFramework-staged `Frameworks` directory, shows the rendered
  frame in a `UIImageView`, saves the RGBA bytes and forwards real scene
  callbacks to `gui_mobile_lifecycle`. On `Seed iOS Test`:
  `launch opened=true create=0 checksum=174162038 source=Frameworks`,
  `sceneWillConnect role=UIWindowSceneSessionRoleApplication`,
  `sceneWillEnterForeground state=created`, `sceneDidBecomeActive
  state=resumed taps=1 saved=4`; backgrounding (Settings) logs
  `sceneWillResignActive state=paused`/`sceneDidEnterBackground
  state=paused`; foreground logs `sceneWillEnterForeground state=paused`/
  `sceneDidBecomeActive state=resumed`. The saved 43008-byte RGBA file
  checksums to `174162038`; the 1206×2622 simulator screenshot contains
  exact pixels for all six tile colors, the board background, heading
  background and white text.
- **IOS6/U I7 `gui_backend_ios` pure-model slice (simulator, 2026-12-19):**
  `seed-libs/gui_platform/src/gui_backend_ios.sd` adds the pure-Seed iOS
  backend over the shared `gui_core`/`gui_mobile` model with safe-area insets
  (`gui_backend_ios_insets`, `safe_width`/`safe_height`), lifecycle/surface,
  touch/key/IME frame draining, tap focus/activate, focused IME pre-edit and
  deterministic tree render checksum. `tests/gui_backend_ios_test.sd` prints
  `ok`. `seed-apps/seed-garden/tests/ios_garden_backend_smoke.sd` builds the
  real 96×112 Seed Garden tree with insets `8/8/0/0` (`safe=96x96`), and
  `ios_garden_backend_gate.sd` compiles host + `ios-simulator-arm64`, boots
  and cleans up `Seed iOS Test`, compares filtered output and checks the
  simulator PPM size/host SHA-256:
  `seed-garden-ios-backend-gate: ok package=seed-garden abi=ios-simulator-arm64
  device="Seed iOS Test" image=174162038 pixels=32270 painted=66
  ppm_sha256=2dad77cb8fc1928d0710d20274ecf33ac12fc4befcd384d261422e4d70eacab7
  host_equal=1`. Swift/UIKit/CoreGraphics host binding is now also delivered:
  `ios_garden_lib.sd` exports `seed_garden_backend_render(out,width,height,
  insets)` (builds the shared Seed Garden tree, applies packed safe-area
  insets through `gui_backend_ios`, writes RGBA) and
  `seed_garden_backend_tap(x,y)`; `SeedGardenBackendView: UIView` in
  `ios_garden_app.swift` draws the CoreGraphics image in a real hosted view,
  forwards touches and logs `backend-ui render reason=selfcheck
  view=SeedGardenBackendView hosted=1 size=96x112 checksum=174162038` plus
  `backend-ui tap reason=selfcheck x=8 y=24 target=1002`. New
  `seed-apps/seed-garden/tests/ios_garden_uikit_gate.sd` builds the dylib and
  `SeedGarden.app`, installs/launches on `Seed iOS Test`, checks both logs,
  the after-tap rerender and a simulator screenshot, then terminates/
  uninstalls the app and shuts down the simulator:
  `seed-garden-ios-backend-uikit-gate: ok package=org.seedlang.seedgarden
  view=SeedGardenBackendView abi=ios-simulator-arm64 device=Seed iOS Test
  image=174162038 painted=66 hosted=1 target=1002 screenshot=ok terminated=1
  uninstalled=1`.
- **Still open:** `ios-arm64` device target/build and device XCFramework
  slice, full Xcode project/asset-catalog staging, permission prompts and
  remaining device services (keychain/UserDefaults/entitlements), VoiceOver
  speech/focus traversal, production/system IME and full widget coverage
  beyond the delivered host binding, device signing and store validation.
  Simulator success is not a device claim.

The iOS promise is macOS plus Xcode, not "build without Xcode". macOS desktop
must keep building without Xcode; this slice does not change that.

## Foundation already present

macOS arm64 and x86-64 emit Mach-O and run a supported subset; the Darwin
runtime, FFI and explicit targets exist, and the simulator now has a shared
dylib/Swift bridge, Seed Garden frame, UIScene/services and simulator
XCFramework slice. Missing: the AArch64 device target/device XCFramework,
full Xcode archive workflow, full runtime services, VoiceOver/UIKit backend,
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

Delivered pure-model slice (2026-12-19): `gui_backend_ios` over
`gui_core`/`gui_mobile` (safe-area insets, lifecycle/surface, touch/key/IME,
tap focus/activate, IME pre-edit, tree render checksum) with host and
`Seed iOS Test` simulator evidence (`image=174162038`, `safe=96x96`,
`ppm_sha256=2dad77cb...`, `host_equal=1`), followed by the Swift/UIKit/
CoreGraphics host slice (`seed_garden_backend_render/tap`,
`SeedGardenBackendView: UIView`, `ios_garden_uikit_gate.sd`) rendering the
`gui_core` tree inside the installed `SeedGarden.app` (`hosted=1`,
`checksum=174162038`, touch selfcheck `target=1002`, screenshot `ok`,
terminate/uninstall/shutdown). Remaining for IOS6: add VoiceOver semantics on
the resulting view tree and complete production IME/widget coverage.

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
