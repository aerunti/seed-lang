# Roadmaps for the current seed-lang variant

Status: active · Baseline: `0.1.8-alpha` · Restored 2026-12-16.

Authority: [../ROADMAP.md](../ROADMAP.md) is the single source of truth for
current priorities and release claims. A file here is a conditional validation
track, never a promise to ship a product.

These tracks were archived out of `seed-lang` in December 2026 "for lack of a
consumer". They are restored because two named consumers now exist:

- **Sprout** (`../../seed-apps/sprout`) — validates a portable desktop UI
  framework on Windows, Linux and macOS. Its `gui_*` API is the contract seed
  for `gui_core`; `gui_platform` has a Linux X11 target implementation behind
  target-resolved `seed_gui_backend.sd`, while the Win32 adapter still runs
  through `seed_gui_backend/windows.sd`.
- **Seed Garden** (`../../seed-apps/seed-garden`) — a deterministic match-3
  core that validates the mobile track. It runs headless, on Android arm64
  emulators and on the iOS simulator through a Swift/UIKit host calling the
  same core; physical-device and store gates remain open.

Rules inherited from the archive, kept deliberately:

- Reimplement against the current subset; do not port old LLVM/grove code,
  generics, traits or closures.
- Evidence over prose: a gate closes with an executed command on a named
  target. Percentages and copied completion claims close nothing.
- Core before products: the UI core and the game core come before any backend.
- A compiler-only smoke test is not a platform claim.

Shared gate vocabulary: **G0** contract → **G1** headless core → **G2** first
real target → **G3** lifecycle/input → **G4** second target → **G5** promotion
with a real consumer. Each track maps its own gate names onto this ladder.

## Index

| Track | Status | Consumer | Gate range |
|---|---|---|---|
| [GUI native](roadmap-gui-native.md) | active (validation) | Sprout | UI0A–UI7 (`gui_core` + `gui_platform` Linux/macOS fixture slices done; UI3b Wayland gates, UI7 Android Activity/JNI private-arena gate on arm64-v8a and x86_64 and iOS Swift/UIKit/CoreGraphics host gate done; UI2b production compositor, UI5–UI6 and VoiceOver/device signing open) |
| [Desktop WebView](roadmap-desktop.md) | conditional | none yet | D0–D7 |
| [Game](roadmap-game.md) | active (G0–G5 Linux x86-64 package slice delivered) | Seed Garden | G0–G5 |
| [Mobile](roadmap-mobile.md) | active (Android test-signed package/AAB/NDK gates x86_64 + arm64 4K/16K cross-builds + iOS simulator slices) | Seed Garden | MP0–MP5, MF0–MF3 |
| [Windows](roadmap-windows.md) | supported subset (beta) | Sprout | W0–W6 |
| [iOS](roadmap-ios.md) | active (iOS simulator slice + `gui_backend_ios` gate) | Seed Garden (after Xcode) | IOS0–IOS7 |

## Ordering decision

Desktop GUI before mobile backends. This follows the `seed-a` evidence:
UI0–UI3 (contract, headless core, layout, text/accessibility) are platform
neutral; UI4 paired Android with Linux only after that core existed; iOS came
last. Reversing the order would fork components and layout into every mobile
backend and would make CI depend on emulators and SDKs before there is anything
to test.

Adjusted after the first implementation slices: the gate order is contract
(UI0A) → headless model (UI1A/UI1B) → `gui_platform` + delegating public
wrappers (UI2a), then Linux X11 (UI3) and Windows promotion (UI2b) against the
same contract. X11 comes before Wayland (UI3b); macOS is UI4. The numbering
here differs from `seed-a` (there UI3 was text, UI4 Android+Linux, UI6
Win/macOS); use the file's gate names, not the old numbers, when comparing.

Current delivered evidence:

- `seed-libs/gui_core/tests/gui_core_test.sd` (model, headless) → `ok` on
  `linux-x86-64`
- `seed-apps/sprout/tests/gui_gates.sd` (`gui` mode; public API, X11 or
  AppKit, including widget `Ctrl+C/V/X` clipboard shortcuts) →
  `linux-sprout-gui: ok` on `linux-x86_64` and `macos-sprout-gui: ok` on
  `macos-arm64` and `macos-x86-64`
- `seed-apps/sprout/tests/gui_gates.sd` (`recovery` mode; shared
  crash-recovery journal, three processes sharing one state root) →
  `linux-sprout-recovery: ok` on `linux-x86_64` and
  `macos-sprout-recovery: ok` on `macos-arm64` and `macos-x86-64`; the
  Wayland gate also runs the same journal phases
- Windows `seed-apps/sprout/tests/gui_gates.sd` (`windows-gui`,
  `windows-process`, `windows-lsp`, `windows-ssh`, `windows-ai` and
  `windows-workbench` modes) → `PASS` / `windows-sprout-*: ok` in the
  interactive Windows lab session with the Win32 FFI in
  `gui_platform/windows.sd` and `seed_gui_backend/windows.sd` owning the
  shared `gui_core` model; the Windows gates are pure-Seed foreground runs
  with no PowerShell/.sh wrapper
- `seed-libs/gui_platform/tests/windows_smoke.sd` (neutral Win32 GDI shim) →
  `ok` / `SMOKE_EXIT=0` on the Windows lab host
- `seed-apps/sprout/tests/gui_gates.sd` (`clipboard` mode; UI6 clipboard) →
  `gui-native-bridge-clipboard: ok` on `linux-x86_64`, `macos-arm64`,
  `macos-x86-64` (cross-process `xclip` / `pbcopy` / `pbpaste`)
- `seed-apps/sprout/tests/gui_gates.sd` (`dialog` mode; UI6 bounded dialogs +
  folder picker) → `linux-sprout-dialog: ok` / `macos-sprout-dialog: ok` on
  the same targets
- `seed-apps/sprout/tests/gui_gates.sd` (`multiwindow` mode; multi-window event
  routing/focus/close) → `linux-sprout-multiwindow: ok` /
  `macos-sprout-multiwindow: ok` on the same targets (cross-window click
  queueing, independent text state, closing one window while the other
  continues); the Wayland gate also runs this fixture with title-targeted
  focus, pointer and configure resize (`RESIZE_OK window_a=500x280
  probe_a=482 probe_b_unchanged=8`)
- `seed-apps/sprout/tests/gui_gates.sd` (pure-Seed runner using structured
  proc_spawn/proc_wait processes, no shell; `wayland` mode runs UI3b Wayland
  client under the minimal headless compositor with a real
  wl_seat pointer/keyboard, xkb keymap, virtual-input control FIFO,
  wl_data_device_manager clipboard and modal dialog/picker surfaces) →
  `linux-sprout-wayland: ok` on `linux-x86_64` (portable fixture including
  clipboard Ctrl+C/V/X and xdg-shell resize, recovery phases, shared
  dialog/picker fixture, terminal gate, editor gate and multi-window fixture
  with title-targeted focus/pointer/configure resize, `SEED_GUI_PLATFORM=wayland`,
  no DISPLAY)
- `seed-libs/gui_platform/tests/gui_backend_android_test.sd` and
  `gui_backend_ios_test.sd` (UI7 pure-Seed mobile backends over
  `gui_core`/`gui_mobile`: lifecycle/surface, tap focus/activation, IME
  pre-edit/cancel, key dispatch, render checksum; iOS adds safe-area insets)
  → `ok` on `linux-x86_64`; `seed-apps/seed-garden/tests/android_garden_gate.sd`
  compiles host + `android-arm64` Seed Garden smoke and compares stdout/PPM
  bytes on `macmini` `seed-avd-arm64` and `seed-avd-arm64-16k` →
  `seed-garden-android-garden-gate: ok ... page_size=4096|16384
  image=174162038 ppm_sha256=2dad77cb... host_equal=1`;
  `ios_garden_backend_gate.sd` runs host + `ios-simulator-arm64` on the
  `Seed iOS Test` simulator with boot/cleanup and prints
  `seed-garden-ios-backend-gate: ok ... device="Seed iOS Test"
  image=174162038 ppm_sha256=2dad77cb... host_equal=1`;
  `android_backend_activity_gate.sd` packages the selected ABI APK
  (`arm64-v8a` or `x86_64`) with `libseedgardengui.so` + `SeedBackendActivity`,
  installs/launches it on `macmini` arm64 4 KiB/16 KiB AVDs and local x86_64
  `seed-avd`, verifies a real tap and teardown →
  `seed-garden-android-backend-activity-gate: ok ... abi=arm64-v8a
  arch=aarch64 page_size=4096|16384` / `... abi=x86_64 arch=x86_64
  page_size=4096 image=174162038 painted=66 touches=1 frame_target=1002
  private_arena=1 forced_stop=1 uninstalled=1`;
  `android_x64_stack_floor_gate.sd` and `android_arm64_stack_floor_gate.sd`
  run shared-library recursion probes on Linux x86_64 and qemu-aarch64 →
  `seed-garden-android-x64-stack-floor-gate: ok host=Linux/x86_64 ping=42
  panic=stack_overflow status=1` and
  `seed-garden-android-arm64-stack-floor-gate: ok host=Linux/qemu-aarch64
  ping=42 panic=stack_overflow status=1`;
  `ios_garden_uikit_gate.sd` builds `SeedGarden.app` + dylib and runs it on
  `Seed iOS Test` → `seed-garden-ios-backend-uikit-gate: ok ...
  view=SeedGardenBackendView ... image=174162038 painted=66 hosted=1
  target=1002 screenshot=ok terminated=1 uninstalled=1`
- `seed-apps/sprout/tests/gui_gates.sd` (`terminal` mode on Linux X11 and
  macOS AppKit; shared backend terminal surface VT subset,
  cells/scrollback/RGB, terminal key input, mouse drag selection and
  Ctrl+Shift+C/V clipboard copy/paste) → `linux-sprout-terminal: ok` on
  `linux-x86_64` (also run by the Wayland gate) and `macos-sprout-terminal: ok`
  on `macos-arm64`/`macos-x86-64`
- `seed-apps/sprout/tests/gui_gates.sd` (`editor` mode on Linux X11 and macOS
  AppKit; shared backend editor surfaces: undo/redo,
  bracket jump, find/replace/goto, diagnostics, hover, completion, zoom/wrap/
  indentation, linked split views and completion Enter key routing) →
  `linux-sprout-editor: ok` on `linux-x86_64` (also run by the Wayland gate)
  and `macos-sprout-editor: ok` on `macos-arm64`/`macos-x86-64`
- `seed-apps/sprout/tests/gui_gates.sd` (`accessibility` mode; UI5 public
  wrappers + real AT-SPI provider driven by external Python GI/libatspi on
  Linux including per-run text attribute ranges, native NSAccessibility
  tree/press action plus attributed-string/style-range per-run text attributes
  on macOS; Windows runs native MSAA/UIA with external per-run `ITextPattern`
  attribute probe via `windows-accessibility`) →
  `linux-sprout-accessibility: ok` on `linux-x86_64`,
  `macos-sprout-accessibility: ok` on `macos-arm64` and `macos-x86-64`;
  `gui_gates.sd orca` runs real Orca 48.6 over the Linux AT-SPI provider →
  `linux-sprout-orca: ok` on `linux-x86_64`
- `seed-apps/sprout/tests/gui_gates.sd` (`ime` mode; UI5C native IBus client +
  isolated daemon/engine with real X11 key events on Linux; NSTextInputClient
  marked text + native keyDown → `interpretKeyEvents` commit on macOS) →
  `linux-sprout-ime: ok` on `linux-x86_64`,
  `macos-sprout-ime: ok` on `macos-arm64` and `macos-x86-64`
