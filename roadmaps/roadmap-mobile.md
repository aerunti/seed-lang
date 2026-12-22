# Mobile roadmap

Status: active (Android + iOS simulator slices) · Baseline: `0.1.8-alpha` · Consumer: `../../seed-apps/seed-garden` · Depends on the AArch64 backend, Linux arm64, Darwin/libSystem, FFI and the mobile SDKs.

## Two products, separate evidence

1. **Mobile platform** — targets, runtime, native bridge, lifecycle, packaging.
2. **Mobile framework** — `gui_core` plus a thin surface/input backend; it
   consumes the framework in `roadmap-gui-native.md` and must not fork it.

A compiler that emits an object is not a platform. A binding demo is not a
framework. Emulator and physical-device evidence are different levels and are
never inferred from each other.

## Prerequisites

| Prerequisite | Why | Current state |
|---|---|---|
| AArch64 code generation | Android/iOS device ABI | first slice: Linux/Android arm64 ELF + iOS simulator arm64 Mach-O (`ios-simulator-arm64`/`shared-ios-simulator-arm64`); device targets open |
| Linux arm64 target | Android toolchain host slice | first slice: static ELF via the arm64 translator, full 372-case corpus validated under `qemu-aarch64`, shared object loads via the system loader; dynamic Seed consumer and Android open |
| Darwin/libSystem + Xcode | iOS simulator, signing, XCFramework | partial (macOS arm64 supported; iOS 26.5 simulator runs executables, shared dylibs with heap/rebases, Seed Garden frame and a Swift/UIKit host; XCFramework, signing and device slices open) |
| JNI / Objective-C bridge | native lifecycle and services | Android JNI scalar + real activity (x86_64 and arm64 16 KiB emulators); iOS Swift host + UIKit app calling Seed dylib exports (RGBA bytes, rules, lifecycle); device bridge and full services open |
| `gui_core` headless core | shared components and layout | see UI1 |

## Gates

### MP0 — Contract and capability freeze

- Freeze the `seed_runtime_*` surface used by a mobile app: frame commands,
  input events, state slots, insets, persistence and time.
- Define evidence levels: LLVM/object → linked → simulator → device build →
  device run → store validated. Higher levels include prerequisites, never
  replace them.

**Exit:** reviewed contract; Seed Garden's headless core still passes unchanged.

### MP1 — Native bridge prototypes (G2)

- Small JNI and Swift/Objective-C hosts exercising ownership, byte passing,
  cancellation and teardown; no UI yet.
- Prototype first with the counter and byte-pipeline slices, not with a game.

**Exit:** the same Seed library runs in both hosts with negative teardown tests.

Prototype delivered for Android x86_64 (2026-12-18): `seed-apps/seed-garden/
android/` is a Java activity that loads a Seed-built shared library and calls
an exported Seed function through JNI; it runs on the Android 16 x86_64
emulator (`SeedJNI nativeAdd(20,22)=42` in logcat and the activity view). The
bridge is scalar-only: byte passing needs JNIEnv access, which the language
does not expose yet, and teardown/cancellation tests are not written. The
A dynamically linked Seed consumer works on x86_64 hosts under `qemu-aarch64`:
the AArch64 writer emits `PT_INTERP`, `DT_NEEDED` and `R_AARCH64_GLOB_DAT`, and
a SEEDLIB marker in the shared object's table segment makes the FFI keep the
Seed stack convention (x4) for Seed `.so` libraries instead of AAPCS64. The
probe app calls `seed_add` from `libmath.so` and prints `42`. The
`android-arm64` mode selects `/system/bin/linker64`, and an arm64 APK with
`lib/arm64-v8a/libseedgarden.so` (AArch64, SONAME) builds, verifies and runs
on the arm64 emulator (`android-36;google_apis;arm64-v8a`) on the arm64
`macmini`. The Android `gui_platform` shim is pure Seed (no C): a full
lifecycle/event-queue/touch/IME/clipboard model in `gui_platform/android.sd`
(tested headless on x86-64 and `linux-arm64`) and a scalar pure Seed JNI
bridge in the Seed Garden activity for ART initially kept scalar state because
the first shared-library slice had no private arena. The AArch64 shared writer
now emits `.dynstr/.dynsym/.hash/.dynamic`/`.rela.dyn` section headers with
page-congruent 16 KiB segments, aligned dynamic tables and `R_AARCH64_RELATIVE`
relocations that give arm64 shared ELFs a private 64 MiB Seed arena (heap/desk/
string/buffer pointers), while JNI exports preserve x19-x29, seed the x86
stack from SP, point MA_GS at the relocated desk slot and shuffle AAPCS64
arguments. The x86-64 shared writer (`android-x86-64`) now reserves the
private 64 MiB arena in the RW segment tail and emits `R_X86_64_RELATIVE`
relocations for heap/desk/string/buffer slots; generated desk and floor loads
are RIP-relative because ART owns `%gs` TLS. On the arm64 `macmini` both AVDs
(4 KiB and 16 KiB pages) run both the legacy scalar activity and the new
`libseedgardengui.so`/`SeedBackendActivity` that renders the shared
`gui_core` tree inside an installed arm64-v8a APK (`checksum=174162038`, real
tap `touches=1 frame_target=1002`, `android_backend_activity_gate.sd`); on the
Android 16 x86_64 `seed-avd` the same Activity gate renders
`checksum=174162038`, routes the real tap (`touches=1 frame_target=1002`) and
tears down (`private_arena=1`). The legacy scalar
`libseedgarden.so`/`MainActivity` bridge remains unchanged on both ABIs. On
both the x86_64 emulator and the
arm64 emulator the legacy activity logs SeedPlatform lifecycle accepted/refused
transitions, surface 1080x2400 dpi=420, insets, and `adb input tap` / `swipe`
report tap result=0 and drag result=1; the arm64 view shows
`SeedPlatform nativeAdd=42`. The same APK also runs on the
`android-36;google_apis_ps16k;arm64-v8a` emulator (`getconf PAGE_SIZE` =
16384): linker64 loads it, lifecycle/surface and `adb input tap` / `swipe`
report tap=0 and drag=1, and the view shows `nativeAdd=42`. The activity's
EditText forwards `adb shell input text` characters to the Seed JNI bridge
(`ime`/`key` events) and its `ClipboardManager` round-trips `seed-clip`. A
real `SeedVisualView` fills an Android `Bitmap` pixel-by-pixel from the Seed
JNI raster (`seedPlatformRenderPixel`: header, background, button,
platform-view marker) and draws it with `Canvas.drawBitmap`; screenshots on
the 16 KiB emulator confirm the exact colors and a tap toggles the button
from green to red. The arm64 host also exposes a real Android accessibility
tree through `SeedVisualView.getAccessibilityNodeProvider`: `uiautomator dump`
sees `Seed visual surface` → `Seed heading SEED` (TextView) and
`Seed button, off`/`on` (clickable Button, bounds `[216,960][864,1440]`) plus
the native `EditText`, and tapping updates the accessible button description
off→on; `ACTION_CLICK` toggles the Seed button through the bridge and
accessibility focus events are emitted. This is an accessibility-service
node-tree check, not a full TalkBack speech session. The Android shim/host
also exposes the `enabled/disabled` state: a Seed-owned toggle control in the
raster flips it, logging `enabled=0 states=513` (visible+disabled) vs
`enabled=1 states=3` (visible+focusable); the disabled button renders gray
(`0x777777`), ignores taps, and its accessibility node reports
`Seed button, off, disabled` with `enabled=false clickable=false`, restoring
`clickable=true` and `action click` on re-enable; verified by screenshots and
`uiautomator dump` on the arm64 16 KiB emulator. The same scalar state is
linked to the native platform view: `seedPlatformLifecycleState` plus
`applyPlatformViewState` logs `platform-view-state lifecycle=2
surfaceEnabled=0 enabled=0` when the surface is disabled (the EditText node
reports `enabled=false` and typed characters are ignored), restores
`enabled=true` and appends typed text on re-enable, and disables on Home
(lifecycle 3 `enabled=0`, stop 4) / restores on resume (lifecycle 2
`enabled=1`).

The same run required two Seed ELF fixes: `.dynamic`/`.dynstr` section headers
(the Android linker looks them up by name) and SysV callee-saved register
preservation on exported functions. The iOS/Swift side is covered by the
MP3/MP4 slices below.

### MP2 — Android target (G3)

- Register `android-arm64`, stage the NDK ABI, build a shared library and drive
  it from a minimal Java host with surface, touch and lifecycle.
- Record emulator API level and ABI explicitly.

**Exit:** Seed Garden's core renders a first frame on the declared AVD.

### MP3 — iOS target (G4)

- Register `ios-arm64` and `ios-simulator-arm64`, Swift host bridge, simulator
  runner and XCFramework. Signing and physical devices stay separate.

**Exit:** the same Seed core renders a first frame on the declared simulator.

Delivered simulator slice (2026-12-19): `shared-ios-simulator-arm64` now
supports heap allocation, `List`/`Buf`/strings, file I/O and dyld rebasing in
loaded dylibs (per-export C prologue/epilogue, Seed stack below the Darwin
syscall save area, rebase stream + fixed-base arena). `seed-apps/seed-garden/
tests/ios_garden_lib.sd` exports the real `garden.sd` rules + `gui_core`
96×112 frame into a Swift-owned RGBA buffer; `ios_garden_host.swift` prints
`ios-garden-swift-host checksum=174162038 colors=8 lifecycle=destroyed
rules=900/21/16162 metrics=1060x2224/class0/cols1/gutter21
state-persist=4/7/42/1 reopen=174162038 missing=0 rgba=ok cgimage=96x112`.
`ios_garden_app.swift` builds a minimal `SeedGarden.app` shown in the
simulator (`UIImageView` + title), saves the same 43008-byte RGBA and its
1206×2622 screenshot contains all six tile colors plus text/background.
`seed_garden_metrics` maps real UIKit bounds/scale/`safeAreaInsets` into
`GuiLifecycle` + adaptive style tokens (`surface=1206x2622 density=489
insets=186,102,0,0 safe=1206x2334 width_dp=394 class=0 cols=1 gutter=24`);
`seed_garden_state_save/load` persists a typed `GuiStateStore` snapshot
across `simctl terminate`/relaunch (`state loaded count=4 taps=1 ...` →
`sceneDidBecomeActive ... taps=2 saved=4`; paused/resumed cycles increment to 3)
with fail-closed malformed/missing tests. The Seed tool
`seed-apps/seed-garden/tools/ios_xcframework.sd` creates the simulator
XCFramework twice and requires identical output
(`ios-xcframework: ok identifier=ios-arm64-simulator deterministic=1
sha256=b90f6bcd...`), stages the slice into the app's `Frameworks`, and the
app logs `source=Frameworks` with the same SHA-256. `SeedGarden.app` uses
`UIApplicationSceneManifest`/`SceneDelegate` and logs real
`sceneWillConnect`/`sceneWillEnterForeground`/`sceneDidBecomeActive`/
`sceneWillResignActive`/`sceneDidEnterBackground` callbacks. `gui_core`
adds bounded fail-closed `GuiPermissions` (`NOT_DETERMINED`/`DENIED`/
`AUTHORIZED`/`LIMITED`, one-shot request, host sync, explicit limited check,
bounded `seed-permission-v1` encode/load); the dylib persists it through
path-pointer exports and the UIScene app syncs real
`CNContactStore.authorizationStatus(for: .contacts)` across
`simctl privacy reset/grant/revoke contacts`
(`notDetermined(0) → authorized(2) check=1 → denied(1) check=0 → 0`), with
malformed snapshot `bad\n` failing closed (`model=invalid(-1) check=-1`,
file unchanged) and recovering after removal. A first UIKit accessibility
backend slice maps the shared `GuiState` model to native `UILabel`/`UIButton`/
`UITextField`, scrollable `UIScrollView` with selectable row buttons,
`UISegmentedControl` tabs and a `UISwitch` platform view through
`seed_garden_uikit_tree`/`_action`/`_ime`. The app self-check logs
`uikit a11y ... class=UIButton ... value=checked traits=button,selected
states=1027`, disabled `traits=button,notEnabled states=513`, masked
`UITextField role=password value=****** states=139`,
`class=UIScrollView role=list label=Choice value=Three states=99 offsetY=16
contentH=98 rows=3`, `class=UISegmentedControl role=tablist label=Section
value=Details segments=3 selectedIndex=1`, `class=UISwitch role=image
label=Platform View value=On switchOn=true`, focused text `states=15`,
`uikit edit widget=1004 text=Café olá! commitEvent=4` and
`uikit ime widget=1004 preedit=çã commitBytes=4`, with no raw password in
logs and native UIKit colors in the simulator screenshot. `ios-arm64`
(device slice), additional OS permission prompts/device services, full Xcode
project/asset staging, real VoiceOver speech/focus traversal and signing
remain open.

### MP4 — Portable lifecycle and services (G3/G4 completion)

- Seed-owned application lifecycle, safe areas, density, persistence and
  platform services behind the frozen contract.
- `gui_core` tree and event dispatch are shared with desktop; only the backend differs.

**Exit:** the same Seed Garden source receives lifecycle events on Android and iOS.

Partial iOS slice (2026-12-19): the UIKit app now uses
`UIApplicationSceneManifest`/`SceneDelegate` and forwards real
`sceneDidBecomeActive`/`sceneWillResignActive`/`sceneDidEnterBackground`/
`sceneWillEnterForeground` callbacks through `seed_garden_lifecycle` into the
shared `gui_mobile` transition table on the simulator: launch logs
`sceneWillConnect role=UIWindowSceneSessionRoleApplication`,
`sceneWillEnterForeground state=created` and `sceneDidBecomeActive
state=resumed taps=1 saved=4`; backgrounding to Settings logs
`sceneWillResignActive state=paused`/`sceneDidEnterBackground state=paused`;
returning logs `sceneWillEnterForeground state=paused`/
`sceneDidBecomeActive state=resumed taps=3 saved=4`. Safe areas/density are
mapped into the shared `GuiLifecycle` + adaptive tokens, and a typed
`GuiStateStore` snapshot persists across simulator terminate/relaunch
(taps/seed/enabled/title). The bounded fail-closed `GuiPermissions` model
(`gui_core`) and dylib file exports are synced with real
`CNContactStore.authorizationStatus(for: .contacts)` through `simctl privacy`
(`notDetermined → authorized → denied → reset`), and malformed permission
snapshots fail closed. Permission prompt UX, additional OS services, device
keychain/UserDefaults, real VoiceOver/IME/full UIKit backend and
physical-device lifecycle remain open.

### MP5 — Production workflow

- Build, package, sign and release gates per platform; documented limits and
  permission manifests. No store claim without device evidence.

**Exit:** a repeatable package passes its declared install/launch/teardown gate.

Partial Android slice delivered (2026-12-19, `linux-x86_64`, Android 16
google_apis/x86_64 `seed-avd`):
`seed-apps/seed-garden/tools/package_android.sd` compiles the native Seed
library (`shared` / `shared android-arm64`), Java `MainActivity` via
`javac`+`d8`, `aapt2` link, `jar` payloads and `zipalign`; native libraries
are stored uncompressed via `jar uf0`, aligned with `zipalign -P 16 4`,
loaded directly with `android:extractNativeLibs="false"`, and the signed APK
is rechecked with `zipalign -c -P 16 4`. `apksigner` signs with a generated
**test-only** key and verifies signature, badging (`org.seedlang.seedgarden`,
`.MainActivity`, minSdk 24, targetSdk 36, native ABI), no `uses-permission`,
and writes `seed-garden-android-<abi>.apk`, `.sha256` and
`seed-garden-android-package.txt` (package/activity/ABI/SDK/size/hashes,
`native_libs=uncompressed`, `native_lib_alignment=16384`,
`extract_native_libs=false`, signer certificate digest,
`signing=test-key-only`, `permissions=none`, toolchain paths and limits). `tests/android_package_test.sd` compiles the
tool, rejects an unsupported ABI, repeats packaging in one output directory
(observer evidence: same test signer certificate
`a8a7638729aa18ac2cc29efa023c3db2a8dc8a64f8bf432595f9b0b4f337e16d`; APK bytes
differ because archive timestamps/signing metadata are not normalized — no
byte-identical APK claim), refuses a tampered APK (`install` status 1), removes
any stale install, installs/launches the signed APK, verifies Seed logs
`lifecycle event=2 rc=0 visible=1`, `surface 1080x2400 dpi=420` and
`render built`, then force-stops and uninstalls (`absent=1`). If no adb device
is online the gate starts `seed-avd` and stops it after. Evidence:
`seed-garden-android-package-gate: ok package=org.seedlang.seedgarden
abi=x86_64 apk_sha256=7391d5ba626181417826683e527282cc4f552a3ec6dbf3e55fa62a7393a86f24
lifecycle=resumed render=ok teardown=absent`. The arm64-v8a package path was also validated end-to-end on the arm64
`macmini` host against both AVDs, with the gate starting and stopping each
emulator from no-device state:
- `SEED_ANDROID_AVD=seed-avd-arm64` (Android 16 `google_apis/arm64-v8a`):
  `seed-garden-android-package-gate: ok package=org.seedlang.seedgarden
  abi=arm64-v8a arch=aarch64 page_size=4096
  apk_sha256=5d8ac247c5395369fabe1315acf4de7bbc14fb87524ead5d8c907fa51eb42c66
  lifecycle=resumed render=ok teardown=absent`.
- `SEED_ANDROID_AVD=seed-avd-arm64-16k` (Android 16
  `google_apis_ps16k/arm64-v8a`):
  `seed-garden-android-package-gate: ok package=org.seedlang.seedgarden
  abi=arm64-v8a arch=aarch64 page_size=16384
  apk_sha256=03b42eeb903179ee88c0e71fd06196aa5cb3ef8f21912894519d50684abde62e
  lifecycle=resumed render=ok teardown=absent`.
Both runs rejected a tampered APK (`status=1`), reused one test signer
certificate across repeat builds, printed `lifecycle=resumed` /
`surface 1080x2400 dpi=420`, force-stopped and uninstalled (`absent=1`), and
left no emulator online. The gate/tool were made portable for macOS
(`shasum -a 256` fallback and ad-hoc `codesign` of the compiled tool).
The 16 KiB direct-load layout was also validated on x86_64 and both arm64
AVDs: both native libraries are `Stored` in the APK, the signed APK passes
`zipalign -c -P 16 4`, and `android_backend_activity_gate.sd` verifies
`nativeloader` loads `base.apk!/lib/<abi>/libseedgardengui.so`
(`direct_apk_load=1`) with `bytes=594476` (x86_64) / `1778226` (arm64).
A test-signed dual-ABI App Bundle slice was added on 2026-12-20:
`tools/package_android_aab.sd` builds `seed-garden-android.aab` (proto
manifest/resources, dex, x86_64 and arm64-v8a `libseedgarden.so`/
`libseedgardengui.so`, minimal `BundleConfig.pb`, versionCode 1/versionName
1.0), verifies its test signature and writes sidecar/descriptor metadata.
`tests/android_aab_gate.sd` (with `BUNDLETOOL_JAR` pointing at bundletool
1.18.3) validates the bundle, builds a universal APK, checks both ABIs,
version/SDK badging and `zipalign -c -P 16 4`, then installs/launches
`.SeedBackendActivity` on x86_64 `seed-avd`, verifying `image=174162038` and
`direct_apk_load=1` before force-stop/uninstall. Evidence on x86_64
`seed-avd` (page_size=4096) and arm64 `seed-avd-arm64-16k` on `macmini`
(page_size=16384):
`PASS: AAB validated and universal APK has both ABIs, 16 KiB alignment and versionCode=1`
and `seed-garden-android-aab-gate: ok package=org.seedlang.seedgarden
format=aab abis=x86_64,arm64-v8a activity=.SeedBackendActivity
arch=x86_64 page_size=4096 version_code=1 image=174162038
direct_apk_load=1 forced_stop=1 uninstalled=1` / `arch=aarch64
page_size=16384 ...`.
A test NDK C/JNI toolchain slice was added on 2026-12-20:
`android/ndk/seedgarden_ndk.c` + `SeedNdkActivity.java` load both
`libseedgarden.so` (Seed JNI) and `libseedgardenndk.so` (NDK Clang JNI) in one
Activity; `package_android.sd ... ndk` discovers the NDK under
`ANDROID_NDK_HOME` or `<sdk>/ndk`, compiles API 24 with the LLVM wrapper and
16 KiB max/common page size, stores the library uncompressed/aligned and
records `ndk_c_library`/`ndk_activity`/`ndk_api=24`/`ndk_source_sha256` in the
descriptor. `tests/android_ndk_gate.sd` installs/launches `.SeedNdkActivity` on
x86_64 `seed-avd` (page_size=4096), verifies
`onCreate seed=42 c=42 abi=x86_64 api=24` and direct APK loading
(`base.apk!/lib/x86_64/libseedgardenndk.so`, `direct_apk_load=1`), then
force-stops and uninstalls (`seed-garden-android-ndk-gate: ok ... ndk_c=42
ndk_api=24 direct_apk_load=1 forced_stop=1 uninstalled=1`). `package_android_aab.sd`/`android_aab_gate.sd` now also compile and package
`libseedgardenndk.so` for both ABIs, validate both via bundletool, and launch
`.SeedNdkActivity` inside the universal APK: x86_64 `seed-avd` and arm64
`seed-avd-arm64-16k` on `macmini` (NDK r30 `30.0.16248370` installed through
`sdkmanager`) both print `PASS: AAB universal APK loads Seed and NDK JNI in
SeedNdkActivity (<abi>)` and the AAB gate summary with
`ndk_library=libseedgardenndk.so ndk_c=42 ndk_api=24 direct_apk_load=1`.
The real arm64 16 KiB NDK path was closed by running
`android_ndk_gate.sd ... arm64-v8a` on `seed-avd-arm64-16k`:
`seed-garden-android-ndk-gate: ok package=org.seedlang.seedgarden
abi=arm64-v8a arch=aarch64 page_size=16384
ndk_library=libseedgardenndk.so seed_jni=42 ndk_c=42 ndk_api=24
direct_apk_load=1 forced_stop=1 uninstalled=1`; local x86_64
`android_ndk_gate` and `android_package_test` remain green.
Still open in MP5: production upload keys/Play App Signing and store
submission, iOS Xcode archive/TestFlight/signing, non-empty permission
manifests/device policy, byte-reproducible APK/AAB or equivalent release
attestation, AAB release signing, broader NDK C app/runtime surface and
physical-device install gates.

## Framework gates (after MP4)

- MF0 — architecture prototypes: ownership, generational handles, display list,
  deterministic software reference; merged into `roadmap-gui-native.md` UI0/UI1.
- MF1 — surface, input and basic text through `gui_core` + `gui_platform`.
  First portable piece: `gui_lifecycle_*` in `gui_core` (validated lifecycle
  transitions, surface size/density, safe-area insets and visible state),
  tested headless and on `linux-arm64` under `qemu-aarch64`. Touch input is
  also portable: `gui_touch_*` tracks up to 10 pointers with bounds checks,
  tap/drag classification by slop, per-pointer cancel and cancel-all.
  Routing is `gui_core_widget_at` (topmost visible widget under a logical
  point, paint order) with `gui_touch_to_logical`/`_physical` converting
  between physical pixels and the 160-dpi logical layout. `gui_core_touch_
  dispatch` delivers a physical point to the target widget with logical
  coordinates, and composite gestures are `gui_touch_pinch_scale` (two-finger
  per-mille), `gui_touch_long_press` (time threshold plus slop) and
  `gui_touch_delta_x/y` for scroll/drag. `gui_mobile` maps Android Activity and
  MotionEvent callbacks into that model (create/start/resume/pause/stop/destroy,
  down/move/up/cancel) and a surface callback cancels stale pointers before
  resizing; tested headless and on `linux-arm64`. A bounded input queue
  (`gui_mobile_queue_*`, capacity 1..64) carries lifecycle and touch events in
  order to the UI loop; dispatch refuses when the queue is full without
  mutating pointer state. Gesture state persists between frames in
  `GuiGestureTracker`: accumulated scroll since the press, one-shot long-press
  firing, and a pinch baseline fixed when the second finger lands (per-mille
  scale, reset when a finger lifts). `gui_mobile_frame` drains the queue once
  per frame: touch events go through `gui_core_touch_dispatch` (density to
  logical, widget target) and feed the tracker, while pause/stop/destroy drop
  pointers and press state. Axis locking keeps a diagonal drag on one scroll
  axis, fling velocity/momentum carry across frames with decay, and consecutive
  moves of one pointer coalesce at enqueue time. Each frame also reports the
  target widget's kind and whether it is an editable text widget, which is
  what a mobile backend needs to raise the soft keyboard (IME). Widgets can
  be marked as platform views (`gui_core_widget_set_platform_view`), and the
  frame reports `platform_view` so the backend forwards that touch to the
  hosted native view instead of treating it as a Seed widget. The frame also
  carries the touch position in the target's local coordinates (`local_x/y`),
  which is what a platform view or a widget handler receives. A touch whose
  target is a platform view is not fed to Seed gestures: the frame marks it
  `forwarded` with action, pointer id and local coordinates for the backend to
  deliver to the native view. A DOWN on a platform view captures that pointer
  (`gui_touch_platform_*`), so moves outside the widget still forward to the
  same view with local coordinates and UP/CANCEL release the capture; a
  surface resize or pause/stop/destroy reports `cancelled=1` with
  `cancel_widget`, pointer and last local coordinates for the backend to send
  a CANCEL. `gui_core_display_list` gives the visible widget paint order with
  bounds, background, text and `platform=1` markers for the basic visual pass
  and hot-seat platform views. A deterministic software raster
  (`gui_canvas_*`, `gui_core_render_tree`) clears/fills ARGB-like pixels with
  clipping and paints visible widgets in creation order; platform views are
  filled with `GUI_RENDER_PLATFORM_COLOR` as the native-hole marker. An embedded
  8x9 ASCII bitmap face (`gui_font_row`, `gui_canvas_draw_text`) now rasterizes
  text with clipping/newlines, and `gui_core_render_tree_text` draws visible
  widget text (never passwords/platform views) over the backgrounds. The raster
  now decodes UTF-8 and embeds 41 Latin-1 glyphs from the same PSF face (é, ú,
  ñ, ç, accented vowels, ¡, ¿, etc.) alongside ASCII; unsupported codepoints
  consume one UTF-8 sequence and draw `?`, with pixel tests for Latin-1,
  emoji fallback and widget-label rendering. Shaped complex/vector text stays
  with the platform text layer. On UP the frame reports the final gesture as
  `GUI_TOUCH_TAP` or `GUI_TOUCH_DRAG` (slop against the accumulated scroll)
  before releasing the press state. A caller-started two-finger pinch is kept
  updated by the frame (`pinch` per-mille) and ended when a finger lifts.
  Keyboard/IME events use the same queue (`gui_mobile_dispatch_key`, codepoint
  in the x slot) and the frame reports how many were drained plus the last
  keycode and committed codepoint. IME composition is its own event
  (`gui_mobile_dispatch_ime`, bounded to 256 bytes): the frame reports the
  last preedit text and its caret, with an empty text meaning cancelled.
- MF2 — layout, components, state, navigation and animation using `gui_core`.
  Animation slice delivered: `gui_animation_new/reset/advance/done/progress/
  ease/value` provide a frame-driven integer tween with clamped duration,
  per-mille progress, linear/quadratic in/out/in-out easings, reverse
  direction and zero-duration completion; no wall clock, so it is deterministic
  across targets (tested on x86-64 and `linux-arm64`). Directional focus
  navigation is also delivered: `gui_core_focus_move(state, window, current,
  direction)` (`GUI_FOCUS_UP/DOWN/LEFT/RIGHT`) picks the nearest visible
  focusable widget in that direction by center distance plus a tripled
  perpendicular penalty, stable-order tie-break, zero at edges, and errors for
  invalid windows/directions/current widgets or other-window widgets; also
  tested on x86-64 and `linux-arm64`. Screen/navigation state is a separate
  bounded stack (`gui_nav_new/push/back/forward/current/focus/set_focus/
  can_back/can_forward/depth`, `GUI_NAV_MAX_DEPTH=32`,
  `GUI_NAV_MAX_ROUTE=256`): routes validate length and non-negative focus,
  pushing from a back-stepped entry truncates redo history, back/forward
  restore each route's saved focus, and full history refuses new pushes until
  a back frees a slot; tested on x86-64 and `linux-arm64`. List/tabs component
  state transitions are delivered too: `gui_core_list_select_next/prev(state,
  widget, wrap)` step selection with wrap or clamping, on first selection
  pick index 0 (next) or last (prev), reject empty/invalid/non-list widgets,
  and queue one `GUI_EVENT_LIST_SELECTION` targeting the widget per changed
  selection (none when clamped unchanged); tested on x86-64 and `linux-arm64`.
  Component activation/state transitions are delivered as well:
  `gui_core_widget_activate` queues `GUI_EVENT_BUTTON_CLICK` for visible
  buttons and `GUI_EVENT_LIST_ACTIVATE` for lists/tabs with a valid selection,
  refusing hidden/non-activatable widgets; `gui_core_widget_commit_text`
  updates visible editable text/password widgets, rejects read-only/hidden/
  non-text widgets, emits `GUI_EVENT_TEXT_CHANGED` only on change (0 and no
  event when identical), and keeps rejected commits side-effect free; tested on
  x86-64 and `linux-arm64`. Enabled/disabled widget state is delivered via
  `gui_core_widget_set_enabled`/`is_enabled`: disabling clears window focus
  when the widget was focused, removes semantic actions, rejects focus/
  activation/commit/list selection, and exposes `GUI_SEMANTIC_STATE_DISABLED`
  in semantic states/snapshot (re-enabling restores focusable/selectable/
  activatable behavior); tested on x86-64 and `linux-arm64`. Checkable buttons expose
  `gui_core_widget_set_checkable/is_checkable` and `set_checked/is_checked`;
  activation toggles `checked` while keeping `GUI_EVENT_BUTTON_CLICK`, and
  `GUI_SEMANTIC_STATE_CHECKED = 1024` appears in semantic states/snapshot
  (disabled activation leaves it unchanged; clearing checkable clears checked). The Android scalar host makes the visual surface keyboard/DPAD
  focusable: focus updates `seedPlatformSetFocused` and semantic states
  (visible|focusable|focused = 7), ENTER/DPAD_CENTER/SPACE invoke the
  checkable button through the accessibility click path (states 1031, taps
  increment), disabled focus drops `FOCUSED` and ENTER is ignored; event
  emission is guarded by `AccessibilityManager.isEnabled()`. Per-node
  semantic states are also exposed: heading `1`, button via
  `seedPlatformSemanticStates` (3/7/1027/1537), and platform view computed
  from lifecycle/surface/caps plus native EditText focus tracked by
  `seedPlatformSetPlatformFocused` (11 default, 15 focused, 513
  caps=0/disabled), logged in `render built`/`platform-view-state` and
  `platform-view-focus`.
  Typed application state slots are delivered as `GuiStateStore`
  (`gui_state_store_new/count/has/remove/clear`, `gui_state_set/get_int`,
  `set/get_bool`, `set/get_text`, `get_kind`): bounded to 64 entries, keys
  1..64 bytes, text <=1024 bytes, UTF-8 text round-trip, type-checked getters
  returning `state type mismatch`, overwrite across types, remove/refill and
  clear; tested on x86-64 and `linux-arm64`. Persistence is deterministic and
  bounded via `gui_state_store_encode` (`seed-state-v1` lines with hex-encoded
  keys/text, `i:`/`b:`/`t:` records, <=160000 bytes) and
  `gui_state_store_load`, which parses into a scratch store, rejects bad
  header/line/type/hex/int/bool/duplicate/oversized entries and only replaces
  the destination on success; round-trip and fail-closed tests run on x86-64
  and `linux-arm64`. File persistence lives in
  `gui_state_file_save/load` (`std.os` + `gui_core`, path <=1024 bytes and no
  NUL, snapshot <=160000 bytes, write + read round-trip, missing/malformed
  fail-closed) with `native_bridge_state_save/load` wrappers; the Android host
  also saves the same `seed-state-v1` snapshot (`button` int, `enabled` bool)
  to app-private `files/seed-state.snap` on accepted pause/stop and
  validates/restores it on accepted resume, verified across `am force-stop` +
  relaunch on the arm64 16 KiB emulator. The snapshot is multi-key
  (`button` int, `enabled` bool, `taps` int counter exposed by the scalar
  shim, plus `text` hex UTF-8 validated/capped at 1024 bytes); a saved
  `button=1 enabled=0 taps=1` restores after `force-stop`, the next tap
  advances `taps=2`, and typed EditText text (`xyz`) is restored with
  `textLen=36` on the arm64 16 KiB emulator. The Android
  scalar raster now renders the UTF-8 heading
  `CAFÉ` using a Latin-1 `É` glyph plus bold/underline styling, followed by
  normal light-blue `olá` using Latin-1 `á`; both gray out (`0x808080`) when
  the surface is disabled, and the virtual accessibility TextView exposes
  `CAFÉ olá`; `Theme.DeviceDefault.NoActionBar` keeps the heading fully
  visible under edge-to-edge API 36 (verified by screenshot pixels: `É`/`á`
  accent rows, full-width underline, blue-ish `olá` and zero bright pixels
  when disabled, plus `uiautomator dump`). Platform-view capabilities are wired to the native host:
  the scalar shim reports `caps=7` (`TOUCH|TEXT|ACCESSIBILITY`) and
  `handle=1`, with a raster caps toggle; caps=0 disables the EditText and
  blocks input (typing ignored) and its touch handler declines events so the
  touch falls through to the Seed surface (`visual-touch x=41 y=97`), while
  caps=7 restores enabled/clickable, text input and accessibility exposure,
  verified by logs, `uiautomator dump` and typing on the arm64 16 KiB
  emulator; the surface-disabled path likewise clears focus and falls through
  (`states=513`, EditText `enabled=false focused=false`). The
  `state_store_persist_test.sd` passes on x86-64, `linux-arm64`, macOS arm64
  and Windows. The linux-arm64 runtime `stat`/`read_dir` now read `st_mode`
  at the AArch64 `struct stat` offset 16 (`stat_mode_offset`), fixing
  file/directory kind detection (previously always 2); the 372-case
  `linux-arm64-corpus` and file persistence tests pass. The Sprout
  public wrappers expose `gui_widget_set_enabled`, `gui_widget_is_enabled`
  and `gui_widget_semantic_states` across backends; Linux/macOS update the
  core model/accessibility flags, and Windows also calls the native Win32
  `EnableWindow` through `win32_widget_set_enabled`; covered by
  `portable_gate.sd` in the Linux/macOS/Windows GUI gates. On Linux/macOS the
  portable backend now draws disabled widgets desaturated (`0x336699` →
  `0x454545`, text `0x808080`), resyncs the widget on enable/disable changes,
  ignores click/key input routed to disabled widgets, clears the disabled
  bit in AT-SPI ENABLED/SENSITIVE states when the core flags carry bit 64,
  and exposes `isAccessibilityEnabled` on macOS; the portable gate checks the
  disabled/re-enabled background pixels. Disabled widgets are also skipped by
  `gui_core_widget_at` hit-testing, so a touch over a disabled widget falls
  through to the enabled widget beneath and `gui_mobile_frame` reports that
  widget as target with no platform-view forward; tested on x86-64 and
  `linux-arm64`.
- MF3 — accessibility, localization and adaptive style; TalkBack/VoiceOver
  evidence on each platform. Localization slice delivered: `gui_localizer_*`
  manages a bounded catalog (`GUI_LOCALE_MAX_ENTRIES=64`, locale 1..32 bytes,
  key 1..128 bytes, text <=512 bytes) with `set`/`get`/`count`/`default`;
  lookup falls back exact locale → base language (before `-`/`_`) → default
  locale → default base, replaces existing keys even when full and refuses new
  keys at the 64-entry limit; tested on x86-64 and `linux-arm64`. Adaptive
  style tokens are delivered: `gui_style_dp_to_px`/`sp_to_px` scale density
  and bounded per-mille font scale (`<=2000`), `gui_style_size_class` maps
  width dp to compact/medium/expanded at 600/840 dp, and
  `gui_style_columns`/`gutter_dp`/`gutter_px` provide responsive column and
  spacing tokens (8/12/16 dp) with `-1` for invalid inputs; tested on x86-64
  and `linux-arm64`.
  Semantic accessibility states are delivered as a bitmask
  (`GUI_SEMANTIC_STATE_VISIBLE/FOCUSABLE/FOCUSED/EDITABLE/READONLY/SELECTABLE/
  SELECTED/MASKED/HAS_IME/DISABLED`) through `gui_core_widget_semantic_states`
  and the
  snapshot `states=` field: focus follows the window, editable follows the
  semantic action, lists/tabs expose selectable/selected, password/masked and
  active IME pre-edit are flagged, hidden widgets expose zero for buttons and
  intrinsic states remain queryable; tested on x86-64 and `linux-arm64`.
  Semantic action execution is delivered via
  `gui_core_widget_perform_action(state, widget, action)`: FOCUS moves the
  window focus without an event, ACTIVATE delegates to button click/list
  activation events, SELECT picks the first list/tab item when none is
  selected (queues `GUI_EVENT_LIST_SELECTION`, no-op when already selected,
  rejects empty lists), and SET_TEXT/SCROLL/unknown/combined or unsupported
  actions fail closed without mutating state; tested on x86-64 and
  `linux-arm64`.
- MF4 — native plugins and platform views; typed, fail-closed capability checks.
  Platform-view host slice delivered: `gui_platform_view_host_new/attach/
  detach/handle/kind/caps/count` plus `gui_core_platform_view_has` and
  `gui_core_platform_view_forward_touch` manage a 32-entry registry
  (`GUI_PV_MAX`) with typed capability bits `TOUCH/TEXT/ACCESSIBILITY/
  LIFECYCLE`, requiring the widget to be marked as a platform view, a
  non-empty kind (<=64 bytes), positive native handle and non-empty known
  caps; duplicates, unknown/combined capability queries, detached entries,
  unmarked widgets, missing TOUCH or invalid touch actions/pointers fail closed
  (forwarding returns the native handle); tested on x86-64 and `linux-arm64`.
  `gui_mobile_platform_view_touch` and `gui_mobile_platform_view_cancel`
  bridge a `GuiMobileFrame` to that host: forwarded touches and resize/pause
  capture cancels resolve the attached native handle (or fail closed when the
  frame has no forwarded touch/cancel or the capability is missing); tested on
  x86-64 and `linux-arm64`.
  Platform-view bounds are cached on attach and resynced with the model layout
  via `gui_core_platform_view_sync_bounds` (returns 1 moved, 0 unchanged,
  fails closed after unmark/detach/invalid widget);
  `gui_platform_view_x/y/width/height` expose the cached native rectangle;
  tested on x86-64 and `linux-arm64`. Lifecycle-bearing mobile frames record
  the last drained lifecycle event (`GuiMobileFrame.lifecycle_event`) and
  `gui_mobile_platform_view_lifecycle(state, host, frame, widget)` resolves the
  native handle only when the frame has a valid lifecycle event, the widget is
  still a platform view and the host entry carries `GUI_PV_CAP_LIFECYCLE`
  (no-event/no-capability/invalid-widget paths fail closed); tested on x86-64
  and `linux-arm64`.

## Validation slice: Seed Garden

`../../seed-apps/seed-garden` is the canonical mobile validation app. Today it
is a deterministic headless match-3 core with tests; that is deliberately the
first slice because it needs no SDK. Android and iOS gates above consume the
same core without forking its rules or fixtures.

Order: headless core → MP1 bridge → MP2 Android → MP3 iOS → MP4 lifecycle →
MF1/MF2 UI → MP5 release. Desktop UI gates (`roadmap-gui-native.md` UI1–UI4)
precede all UI work here.

## Non-goals

- A second UI framework for mobile.
- Claiming iOS support from an LLVM object or a simulator-only run.
- Porting `seed-a`'s JNI/C/Objective-C shells verbatim.
- Game-engine packaging (AppImage/MSIX/Flatpak) before the core exists.

## Risks

| Risk | Mitigation |
|---|---|
| Mobile prerequisites block all work | Start with the headless core, which needs no target |
| Rules fork between desktop and mobile | One Seed source, one fixture corpus |
| Emulator evidence overread | Declared evidence levels; device claims stay separate |
| Framework breadth before usability | MF1–MF4 only after MP4 |
