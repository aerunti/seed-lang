# Mobile roadmap

Status: planned · Baseline: `0.1.8-alpha` · Consumer: `../../seed-apps/seed-garden` · Depends on the AArch64 backend, Linux arm64, Darwin/libSystem, FFI and the mobile SDKs.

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
| AArch64 code generation | Android/iOS device ABI | planned |
| Linux arm64 target | Android toolchain host slice | first slice: static ELF via the arm64 translator, full 372-case corpus validated under `qemu-aarch64`, shared object loads via the system loader; dynamic Seed consumer and Android open |
| Darwin/libSystem + Xcode | iOS simulator, signing, XCFramework | partial (macOS arm64 supported) |
| JNI / Objective-C bridge | native lifecycle and services | Android JNI scalar prototype (x86_64 emulator); iOS/Swift host not started |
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
bridge in the Seed Garden activity for ART, where a shared library cannot run
the runtime entry stub (no allocation). On both the x86_64 emulator and the
arm64 emulator the activity logs SeedPlatform lifecycle accepted/refused
transitions, surface 1080x2400 dpi=420, insets, and `adb input tap` / `swipe`
report tap result=0 and drag result=1; the arm64 view shows
`SeedPlatform nativeAdd=42`. The AArch64 shared writer emits
`.dynstr/.dynsym/.hash/.dynamic` section headers with page-congruent 16 KiB
segments and aligned dynamic tables, and JNI exports preserve x19-x29, seed
the x86 stack from SP, point MA_GS at zeroed data and shuffle AAPCS64
arguments into the Seed register map. The same APK also runs on the
`android-36;google_apis_ps16k;arm64-v8a` emulator (`getconf PAGE_SIZE` =
16384): linker64 loads it, lifecycle/surface and `adb input tap` / `swipe`
report tap=0 and drag=1, and the view shows `nativeAdd=42`. The activity's
EditText forwards `adb shell input text` characters to the Seed JNI bridge
(`ime`/`key` events) and its `ClipboardManager` round-trips `seed-clip`. A
real `SeedVisualView` fills an Android `Bitmap` pixel-by-pixel from the Seed
JNI raster (`seedPlatformRenderPixel`: header, background, button,
platform-view marker) and draws it with `Canvas.drawBitmap`; screenshots on
the 16 KiB emulator confirm the exact colors and a tap toggles the button
from green to red.

The same run required two Seed ELF fixes: `.dynamic`/`.dynstr` section headers
(the Android linker looks them up by name) and SysV callee-saved register
preservation on exported functions. iOS/Swift side not started.

### MP2 — Android target (G3)

- Register `android-arm64`, stage the NDK ABI, build a shared library and drive
  it from a minimal Java host with surface, touch and lifecycle.
- Record emulator API level and ABI explicitly.

**Exit:** Seed Garden's core renders a first frame on the declared AVD.

### MP3 — iOS target (G4)

- Register `ios-arm64` and `ios-simulator-arm64`, Swift host bridge, simulator
  runner and XCFramework. Signing and physical devices stay separate.

**Exit:** the same Seed core renders a first frame on the declared simulator.

### MP4 — Portable lifecycle and services (G3/G4 completion)

- Seed-owned application lifecycle, safe areas, density, persistence and
  platform services behind the frozen contract.
- `gui_core` tree and event dispatch are shared with desktop; only the backend differs.

**Exit:** the same Seed Garden source receives lifecycle events on Android and iOS.

### MP5 — Production workflow

- Build, package, sign and release gates per platform; documented limits and
  permission manifests. No store claim without device evidence.

**Exit:** a repeatable package passes its declared install/launch/teardown gate.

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
  widget text (never passwords/platform views) over the backgrounds. Shaped
  Unicode/vector text stays with the platform text layer. On UP the frame reports the final gesture as
  `GUI_TOUCH_TAP` or `GUI_TOUCH_DRAG` (slop against the accumulated scroll)
  before releasing the press state. A caller-started two-finger pinch is kept
  updated by the frame (`pinch` per-mille) and ended when a finger lifts.
  Keyboard/IME events use the same queue (`gui_mobile_dispatch_key`, codepoint
  in the x slot) and the frame reports how many were drained plus the last
  keycode and committed codepoint. IME composition is its own event
  (`gui_mobile_dispatch_ime`, bounded to 256 bytes): the frame reports the
  last preedit text and its caret, with an empty text meaning cancelled.
- MF2 — layout, components, state, navigation and animation using `gui_core`.
- MF3 — accessibility, localization and adaptive style; TalkBack/VoiceOver
  evidence on each platform.
- MF4 — native plugins and platform views; typed, fail-closed capability checks.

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
