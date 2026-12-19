# Adaptive UI framework roadmap

Status: active (validation track) · Baseline: `0.1.8-alpha` · Consumer: `../../seed-apps/sprout` · Depends on `seed-libs/gui_core`, `seed-libs/gui_platform` and a target window/input backend.

## Decision

`seed-a` replaced a GTK4-first native GUI with a Seed-owned, renderer-neutral
adaptive UI framework. That direction holds: components, layout, text,
semantics and state are defined once; backends provide windowing, presentation,
input and system integration.

The current subset has no generics, traits, closures or async. This track does
not port `grove-ui-*`. It promotes the backend-neutral `gui_*` surface already
working in Sprout into reusable packages and adds backends one at a time.
Sprout is the validation app, not a separate UI toolkit.

Order (adjusted after the first implementation slices): the contract and
platform boundary are the gating items, not desktop ordering. Linux (the
reference/CI target, X11 on the actual Void host) and Windows promotion can
proceed independently against the same `gui_platform` contract. X11 comes
first; Wayland is a separate gate. Mobile starts only after the neutral core
and mobile prerequisites exist.

## Boundary

```text
Sprout (commands, documents, widgets, events)
  -> seed-libs/gui_core      : handles, tables, layout tree, event queue, snapshot
  -> seed-libs/gui_platform  : window/surface/text/focus/DPI/pixel/event contract
  -> target override         : src/gui_platform/<linux|windows|macos>.sd
  -> native C shim           : native/linux.c (X11 + Xft + fontconfig)
```

| Package/file | Responsibility |
|---|---|
| `seed-libs/gui_core` | portable model, single-source v0.13 tables, list state, splitters, layout apply, event catalogue, deterministic snapshot |
| `seed-libs/gui_platform` | frozen narrow backend contract; `linux.sd` target implementation; portable refusal fallback |
| `seed-libs/gui_platform/native/linux.c` | X11/Xft/fontconfig shim; flattens XEvent into scalars (`sgp_*`, `libseed_gui_linux.so.1`) |
| `sprout/experiments/sprout_gui/seed_gui_backend.sd` | target-resolved backend declarations; `seed_gui_backend/linux.sd` maps to core+platform, `windows.sd` keeps Win32 |
| `gui_test` | still a planned package; the current headless checks live in `gui_core_test.sd` and backend test hooks |
| `gui_backend_win32` / `gui_backend_macos` | planned; Windows promotion UI2b, macOS UI4 |
| `gui_native_bridge` | planned; folder picker, clipboard, dialogs, later platform services |

There are no callbacks: messages are values and handlers are explicit IDs or a
caller-owned dispatch loop. FFI carries at most six integer/pointer scalars;
C shims own native structs/events and return scalars.

## Gates

### UI0A — Contract freeze and classification (G0)

Status: contract recorded and typechecked on Linux; documentation is the
evidence. Windows gate re-run remains open (see UI2b).

- Freeze the full v0.13 event catalogue from `sprout_win32.c`: codes 1..65,
  split into input/presentation (1..9) and application-command requests
  (10..65) by `gui_core_event_is_input` / `gui_core_event_is_command`.
- Freeze handle namespaces: windows are 1..N; widgets are `GUI_WIDGET_BASE`
  (1000) + index so window and widget `int` handles cannot collide.
- Freeze `seed-libs/gui_platform` operations (open/close/flush/dpi, window
  create/destroy/show/move/fill/text/title/focus/close-protocol/pixel,
  next_event and event window/x/y/key/char) and the FFI shim rules.
- On macOS a C shim must use an absolute `from` path or a file name without
  the `.dylib` suffix: the compiler treats a relative extern ending in
  `.dylib` as a Seed-ABI library. The AppKit shim is therefore
  `libseed_gui_macos.so` (a Mach-O dynamic library) loaded from an absolute
  `DYLD_LIBRARY_PATH`; Apple Silicon also needs an ad-hoc `codesign -s -`.
- Decide: the first Linux slice draws directly through Xft; the
  renderer-neutral display list and software rasterizer are deferred explicitly
  and need a `gui_render` gate before UI5 (or a declared non-goal).

### UI1 — `gui_core` model (G1)

Status: UI1A and UI1B complete on `linux-x86-64`.
Evidence: `seed-libs/gui_core/tests/gui_core_test.sd` prints `ok` and is in
`tests/units.txt` + `catalog.json`.

- UI1A: window/widget identity, UTF-8 text, bounds and the full nine-anchor
  table, regions, splitters, binary layout tree with reuse rejection,
  non-blocking event queue, deterministic `gui_core_snapshot`.
- UI1B: list/tab items and 0-based selection (`add` returns index, remove/set
  item text, get selected index), widget attributes (readonly, password,
  tooltip, glyph, background, image, language, symbol font, code surface),
  cursor line/column, per-window focus, panel preferences, menus, splitter
  collapse/toggle/resize/auto-collapse, layout apply pass and region/widget
  size queries.
- Anchor reflow on window resize is delivered (`gui_core_window_resize` applies
  the layout tree and all nine v0.13 anchors; covered by headless tests and the
  Linux/macOS GUI gates). Session read/write and workspace entry operations
  live in the shared backend, not in the model.
- Still outside the model: the shared Linux/macOS backend now owns the bounded
  terminal surface core (VT subset, 25x80 grid, 200-row scrollback, cell
  styles/RGB, readback/key-input routing, 8x16 px mouse drag selection and
  Ctrl+Shift+C/V clipboard copy/paste) and the editor surface core
  (64-entry undo/redo history, bracket jump/select, UTF-8 line/column goto,
  find/count/find-again/replace-one/replace-all with ASCII case folding and
  whole-word matching, diagnostics range storage and linked-peer sync, hover
  and completion popup state with Up/Down/Enter/Esc key routing, in-memory
  zoom 70-200, word wrap and indentation settings, linked split editor sync of
  text/dirty/diagnostics/journal). Full terminal parity (PTY/process wiring,
  scroll regions, mouse-wheel scrolling, rendered selection highlight and
  remaining VT details), RTF/HTML/PDF preview rendering, rendered syntax/
  diagnostic underlines and mouse-pointer hover coordinates stay open. The editor recovery journal is delivered in the
  shared backend, not in the model (UI3/UI4 gate evidence above).

### UI2a — `gui_platform` and delegating `seed_gui.sd` (G2)

Status: complete on `linux-x86-64` and both macOS targets. The Windows backend
file move was validated by running `gui_gates.sd windows-gui`'s smoke
binary on the Windows lab host (window/event loop, DPI, RichEdit, clipboard,
UI Automation, splitters: PASS); the old Win32 adapter is still what Windows
uses (see UI2b).

- `seed-libs/gui_platform` exists with `src/gui_platform.sd` (portable refusal
  fallback) and `src/gui_platform/linux.sd` (target override).
- `seed_gui.sd` imports target-resolved `seed_gui_backend.sd`; the Linux backend
  consumes `gui_core` + `gui_platform`; numeric tables (kind/anchor/region/
  panel/orientation/edge) come from `gui_core` only.
- The old `sprout_linux.c`/`seed_gui_linux_backend.sd` files are gone; the C
  shim lives in the package. `seed_gui_backend/windows.sd` keeps the Win32
  backend behind the same public wrappers.

### UI2b — Promote the Windows backend (G2)

Status: complete. `seed-libs/gui_platform/src/gui_platform/windows.sd` owns all
Win32 FFI: the 96 legacy `sprout_win32.dll` exports behind `gui_platform_win32_*`
extension wrappers and the full neutral contract implemented through the new
GDI shim `native/windows.c` (`libseed_gui_windows.dll`). `seed_gui_backend/
windows.sd` now owns the shared `gui_core` model (window 1..N, widgets
`GUI_WIDGET_BASE`+index, splitters/nodes 1..N, regions/menus/text/focus/
visibility/events) and maps model handles to native Win32 handles; the
`legacy_*` layer calls the native adapter with those handles so RichEdit,
terminal, DPI, clipboard and accessibility behavior is preserved. The Windows
test hooks in `seed_gui_test.sd` translate model handles to native handles
before calling the Win32 conformance functions. The Windows gate script,
workbench gate and release/NSIS package now build and ship
`libseed_gui_windows.dll` alongside `sprout_win32.dll`.

Evidence on the Windows lab host (`windows`, interactive console session):
- `windows_gate.sd` compiled for PE with `seed0` and run as `gate.exe --smoke`:
  `PASS: window/event loop and Seed events, layout tree, GDI text and RichEdit
  document surface, per-monitor DPI, text and button keyboard input, IME
  context, widget accessibility, clipboard, and all three splitters`,
  `GATE_EXIT=0`.
- Neutral contract smoke `seed-libs/gui_platform/tests/windows_smoke.sd`
  compiled for PE and run as `windows_smoke.exe` with
  `libseed_gui_windows.dll`: `ok`, `SMOKE_EXIT=0` (open/DPI/window/title/show/
  child window/fill/text/pixel golden/clipboard round-trip/destroy/close).
- Pure-Seed `gui_gates.sd windows-ai` (`windows-sprout-ai: ok`) and
  `gui_gates.sd windows-workbench` pass on the interactive Windows lab host:
  recovery, syntax, terminal layout, Markdown/HTML/WebView2 preview, PDF
  text/raster/OCR, SSH password/config match, LSP workbench, two ConPTY
  sessions, SSH explorer/SFTP, and the asynchronous AI SSE fixture.

- **Exit:** `tests/gui_gates.sd windows-gui` passes on Windows against the
  packaged backend (met; the runner now compiles both DLLs).

### UI3 — Linux backend, first new target (G3)

Status: slices delivered on `linux-x86-64` through the public API, including
anchor reflow on real window resize, the modal folder picker and multi-window
lifecycle/event queueing. Evidence: `seed-apps/sprout/tests/gui_gates.sd`
modes `gui`, `dialog`, `multiwindow` and `recovery` print `linux-sprout-gui:
ok`, `linux-sprout-dialog: ok`, `linux-sprout-multiwindow: ok` and
`linux-sprout-recovery: ok` under Xvfb.

Delivered:

- X11 window/surface through `gui_platform`; all nine v0.13 widget kinds
  (`panel`, `button`, `text`, `label`, `list`, `password`, `status`, `tabs`,
  `image`) drawn with Xft2/fontconfig (`sans-12` → DejaVu Sans, core-font
  fallback), per-kind/background colours, password masking, list items and
  selection marker.
- Native click and key events routed to the focused editable widget; focus
  switching between two text widgets proven with `xdotool`.
- DPI query, widget/region sizes, cursor tracking, pixel readback golden
  (`backend_test_widget_pixel`) and golden snapshot (`backend_test_snapshot`).
- Widget clipboard shortcuts on editable `text` widgets: `Ctrl+C` copies the
  focused text to the system clipboard, `Ctrl+V` appends plain clipboard text
  (cursor semantics remain end-of-text in the portable model), `Ctrl+X` copies
  and clears; masked/password widgets never copy their plain text and readonly
  widgets reject paste/cut. Verified by the GUI gate on X11 and macOS.
- Crash-recovery journal in `seed_gui_backend/portable.sd`: document keys per
  editor widget, cached buffer switching/restore, dirty tracking, bounded
  escaped-line journal at `$HOME/.config/sprout/recovery-v1.txt` (override
  `SPROUT_STATE_DIR`; max 32 dirty documents, 16 KiB key, 4 MiB text, 32 MiB
  total, atomic temp+rename, corrupt files rejected and reported via
  `gui_user_recovery_status()`). Evidence: `gui_gates.sd recovery` on Linux and
  macOS runs write/crash, restore/clean and empty phases as separate
  processes; the Wayland gate also runs the same phases.
  Multi-window lifecycle/event routing, anchor reflow on resize, folder picker
  and the four bounded dialogs are delivered; session read/write and workspace
  create/move/delete/parent checks are delivered file-backed under
  `$HOME/.config/sprout` (or `SPROUT_STATE_DIR`).

Still open in UI3:

- Production IME coverage beyond the UI5C IBus/marked-text gates, real Orca
  sessions and rich per-run AT-SPI text styling (role/name/state/action,
  Text/EditableText including clipboard and multi-selection, widget attributes,
  Cache and text/caret/selection events are delivered in UI5B), full terminal
  parity (PTY/process wiring, scroll regions, selection highlight and remaining
  VT details), RTF preview rendering, the full workbench and packaging;
  Wayland still needs a production compositor/seat and packaging evidence
  (clipboard, dialogs, picker, real-seat input and resize configure run under
  the headless compositor). The shared editor surface core is delivered (see
  `seed-apps/sprout/tests/gui_gates.sd editor` on Linux and macOS).
- Software surface/display list if the `gui_render` decision keeps
  renderer-neutral claims alive.

### UI3b — Wayland backend (G3)

Status: first slice delivered on `linux-x86_64`. The Linux target override now
dispatches at runtime between X11 and Wayland (`SEED_GUI_PLATFORM=wayland`, or
`WAYLAND_DISPLAY` without `DISPLAY`); both shims are linked by Linux fixtures
(`libseed_gui_linux.so.1` + `libseed_gui_wayland.so.1`). Implementation:
- `seed-libs/gui_platform/src/gui_platform/linux_wayland.sd` defines the
  Wayland contract implementation; `linux.sd` holds the dispatcher.
- `native/wayland.c` uses `wl_compositor` + `xdg-shell` toplevels, `wl_shm`
  ARGB8888 buffers painted with cairo (fontconfig system font), logical child
  widgets composited into the parent surface, xkbcommon keyboard and pointer
  seat listeners (Ctrl+C/V/X, BackSpace, arrows, UTF-8 keysyms) and xdg
  toplevel configure resize handling. The `sgpwl_test_*` queue-injection hooks
  were removed; Linux `gui_platform_self_driven()` is false.
- `tests/wayland_headless.c` is a minimal headless compositor built with
  `wayland-server` (wl_compositor v4, wl_shm, xdg_wm_base v2,
  wl_data_device_manager v3) and a real `wl_seat` v4 advertising pointer and
  keyboard capabilities. It emits an xkbcommon keymap, tracks mapped surfaces,
  sends keyboard enter/key/modifiers, pointer enter/motion/button, and
  xdg_toplevel configure resize events. A virtual-input control FIFO
  (`type <text>`, `key <name|ctrl+x>`, `pointer x y`, `resize w h`) drives that
  seat from the gate.
- Wayland clipboard: `native/wayland.c` binds `wl_data_device_manager`, creates
  a `wl_data_device`/`wl_data_source` and offers `text/plain;charset=utf-8`
  (plus `text/plain` aliases); paste requests a `wl_data_offer.receive` via a
  pipe while pumping the Wayland queue, with a local owner fallback. Ctrl+C/V/X
  arrive through real `wl_keyboard` events.
- Wayland dialogs, folder picker and resize: `sgpwl_dialog_run`/
  `sgpwl_pick_folder` create modal xdg-shell toplevel surfaces, render with
  cairo and consume compositor keyboard events; input/password (2048-byte
  bound, masked password), select/quick_open (12 visible rows) and the sorted
  directory picker (`SPROUT_PICKER_DIR`/`HOME`) match the X11/AppKit contract.
  `dialog_gate.sd`, `portable_gate.sd`, `terminal_gate.sd` and
  `editor_gate.sd` are driven entirely
  by compositor control commands through `wl_seat`/`wl_keyboard`/`wl_pointer`
  and xdg configure.
- Evidence: `seed-apps/sprout/tests/gui_gates.sd wayland` runs the
  shared portable, recovery, dialog, terminal and editor fixtures with
  `SEED_GUI_PLATFORM=wayland` and no DISPLAY under that compositor:
  `PASS: public gui_* API, ...` (including real-seat Ctrl+C/V/X and resize),
  recovery write/verify/empty, `dialog_gate.sd` (input `hello`, password
  `s3cret`, select `Three`, quick_open `beta`, cancel empty, picker
  `pick/alpha`), `terminal_gate.sd` (shared terminal surface + key routing)
  and `editor_gate.sd` (shared editor surface + completion accept key)
  / `linux-sprout-wayland: ok`.

Still open in UI3b: production compositor builds (Weston was unavailable in
the Void repo due to a libdisplay-info SONAME mismatch and was replaced by the
headless compositor with a synthetic virtual-input control FIFO); multi-window
on Wayland is implemented in the shim but covered only by the X11/macOS
multiwindow gates; packaging and real compositor evidence remain open.

### UI4 — macOS backend (G4)

Status: first AppKit slice complete on `macos-arm64` (Mac mini, macOS 26.6.2)
and `macos-x86-64` (MacBook, macOS 14.8.9). Evidence:
`seed-apps/sprout/tests/gui_gates.sd gui` (same `portable_gate.sd`
fixture as Linux: all nine widget kinds, AppKit text drawing, focus routing
between two text widgets, pixel golden, DPI, layout and snapshot) prints
`macos-sprout-gui: ok`. The shim is `seed-libs/gui_platform/native/macos.m`
(`libseed_gui_macos.so`); Apple Silicon binaries are ad-hoc signed. SSH has no
Accessibility permission for OS-level synthetic events, so the gate posts
NSEvents through the NSApplication queue test hook instead of `CGEventPost`.

Widget clipboard shortcuts (`Ctrl+C/V/X` on editable text widgets, wiring
`NSPasteboard`) and the shared crash-recovery journal are delivered through
the shared model/backend; evidence is `gui_gates.sd gui` and
`gui_gates.sd recovery` (`macos-sprout-gui: ok`,
`macos-sprout-recovery: ok` on both `macos-arm64` and `macos-x86-64`).

Still open in UI4: full VoiceOver/NSAccessibility (external AX
client/VoiceOver session, notifications and text/selection interfaces),
production system IMEs beyond the NSTextInputClient gate, menu bar/keyboard
conventions, macOS packaging/install and the full workbench. Multi-window
lifecycle/event routing, anchor reflow on resize, the four bounded dialogs,
folder picker and session/workspace operations are delivered through the
shared model/backend and covered by the macOS GUI/dialog/multiwindow gates
(`macos-sprout-gui`, `macos-sprout-dialog`, `macos-sprout-multiwindow: ok` on
both `macos-arm64` and `macos-x86-64`).

- AppKit window/input/accessibility and packaging; start after the contract is
  stable.
- **Exit:** the same Sprout-shaped fixture passes a macOS smoke gate on a named
  macOS target (met for the fixture slice on both archs; not yet for the full
  workbench).

### UI5 — Text, IME and accessibility in the contract

Status: **UI5A** headless core, **UI5B** public wrappers/native mappings and
**UI5C** native IME slices delivered.
- Semantic model: stable role names from widget kind (masked text/password
  never expose their value; explicit label override with text/tooltip/glyph
  fallback), semantic action bitmask (`focus`, `activate`, `set_text`,
  `select`, `scroll`), `gui_core_widget_focusable`, and
  `gui_core_focus_next` forward/reverse traversal of visible focusable widgets
  with wrap-around. `gui_core_semantic_snapshot` emits a deterministic
  accessible-tree string that omits hidden widgets and password text.
- Bounded IME pre-edit in the model: `gui_core_widget_ime_set_preedit` accepts
  up to 256 UTF-8 bytes with a cursor on a UTF-8 boundary on editable text
  widgets; `ime_preedit`/`ime_cursor` read it back; `ime_commit` appends and
  clears, `ime_cancel` clears without changing widget text.
- **Headless text shaping, bidi and emoji clusters:** `gui_core_text_shape`
  (`gui_text_shape`/`gui_text_shape_trace` in `seed_gui.sd`) validates UTF-8
  and limits, segments grapheme clusters (combining marks, variation selectors,
  emoji modifiers, ZWJ families, flag pairs, keycaps, Hangul jamo) with
  deterministic byte lengths/display widths (`GuiTextShape`: `codepoints`,
  `clusters`, `runs`, `base_rtl`, `display_width`, `lines`, `wrapped_lines`,
  `emoji_clusters`, `rtl_clusters`), detects RTL base paragraphs and LTR/RTL
  run splits, and emits a bounded cluster trace for golden tests. The existing
  `gui_core_text_measure` now delegates to the same cluster engine, so ZWJ
  family/flags/keycaps count two columns instead of double-counting mark or
  ZWJ code points. Evidence: `seed-libs/gui_core/tests/gui_core_test.sd`
  prints `ok` (including ZWJ family `0:25:2:L:ejm`, flag `0:8:2:L:ef`, keycap
  `0:7:2:L:ekm`, combining mark and mixed Arabic/Latin bidi runs), and
  `gui_gates.sd text` runs `text_gate.sd` through the public wrappers on
  Linux (`linux-sprout-text: ok`), `macos-arm64`/`macos-x86-64`
  (`macos-sprout-text: ok`) and Windows (`windows-sprout-text: ok`).
  Linux native rendering now loads PangoCairo/HarfBuzz dynamically
  (`native/linux_text.inc`) and uses shaped layouts in both X11 (cairo-xlib
  surface) and Wayland (cairo image surface), keeping the Xft/cairo fallback
  when Pango runtime libraries are absent. Evidence: `gui_gates.sd text` on
  Linux also runs `linux_text_native.sd` under Xvfb
  (`X11_SHAPING=1`, `WIDTHS ... family=15 separate=60`, `X11_TEXT_INK=216`,
  `linux-text-native: ok`) and `wayland_text_native.sd`
  (`WAYLAND_SHAPING=1`, `WAYLAND_WIDTHS ... family=15 separate=60`,
  `wayland-text-native: ok`), and the full `gui_gates.sd wayland` gate still
  passes (`linux-sprout-wayland: ok`). Linux normal process exit now uses
  `exit_group` so native helper threads (Pango fontconfig worker) terminate
  with the process.
  Windows GDI rendering now dynamically loads `dwrite.dll`/`d2d1.dll`
  (`native/windows_text.inc`) and lays out bidi/emoji/Arabic text with
  `IDWriteTextFormat`/`IDWriteTextLayout`, drawing through
  `ID2D1DCRenderTarget::DrawTextLayout` with `ENABLE_COLOR_FONT` so system font
  fallback and COLR/CPAL color emoji render on the GDI DC. When DirectWrite or
  Direct2D is unavailable it falls back to dynamic Uniscribe (`usp10.dll`:
  `ScriptItemize`/`ScriptLayout`/`ScriptShape`/`ScriptPlace` +
  `ExtTextOutW(ETO_GLYPH_INDEX)`) and then GDI `TextOutW`/`DrawTextW`; the
  neutral `native/windows.c` shim and `sprout_win32.c` status/conformance/editor
  GDI text all use the unified path and `sgp_text_directwrite_available`
  exposes the primary backend. Evidence: `gui_gates.sd windows-text` on the
  interactive Windows desktop runs `windows_text_native.sd`
  (`WINDOWS_SHAPING=1`, `WINDOWS_DIRECTWRITE=1`, `WINDOWS_WIDTHS latin=35
  arabic=22 isolated=30 family=13 separate=55`, `WINDOWS_TEXT_INK=92`,
  `WINDOWS_COLOR_PIXELS=93`,
  `PASS: Windows DirectWrite/Uniscribe shaping, bidi and color emoji
  pixels/metrics`, `windows-text-native: ok`, `windows-sprout-text: ok`) and
  existing `windows-gui` and `windows-bridge` still pass. Compiler regression
  after the exit_group change:
  `make -C seed-lang test-native JOBS=4` -> `test-native: pass=372 fail=0
  skip=0` / `test-native: ok`; `make -C seed-lang compiler` -> `compiler: ok
  (76 targets vs reviewed goldens, 95 negatives, ...)`; the intentional ELF
  exit instruction change was re-anchored with `seed_bootstrap_record`
  (98 corpus `.sha` files, behavior goldens unchanged) and `make -C seed-lang
  seed0-diff` -> `seed0 differential: fails=0`; `gates-fast` is now green after
  refreshing the vendored process/store copies (including portable
  `process_spawn.sd`) and removing stale script exceptions.
- **UI5B public wrappers:** `seed_gui.sd` exports `gui_widget_semantic_role`,
  `gui_widget_set_semantic_label`, `gui_widget_semantic_label`,
  `gui_widget_semantic_actions`, `gui_widget_focusable`, `gui_focus_next`,
  `gui_semantic_snapshot`, and `gui_widget_ime_set_preedit/preedit/cursor/
  commit/cancel`. Linux/macOS route through `seed_gui_backend/portable.sd`;
  Windows shares the same model wrappers and keeps its legacy native controls.
- **Linux AT-SPI mapping:** `native/linux_accessibility.inc` (included by
  `linux.c`, GIO/libgio) connects to the accessibility bus and registers an
  `org.a11y.atspi.Accessible`/`Action`/`Component`/`Text`/`EditableText`/
  `Application`/`Socket` provider plus `/org/a11y/atspi/cache` `Cache` object
  for the X11 window tree. `portable.sd` syncs semantic role/label/description,
  states, action bits and (for text/password widgets) the exposed text with
  masked password content and caret position on create/move/show/focus/label/
  readonly/typing changes; button `DoAction(0)` queues a native click into the
  event loop. Evidence:
  `seed-apps/sprout/tests/gui_gates.sd accessibility` runs
  `accessibility_gate.sd` under Xvfb + `dbus-run-session` and drives the real
  accessibility bus from `atspi_probe.sd` (Seed FFI over libatspi/libdbus): finds roles
  `button`/`label`/`entry`/`password text`, checks names/states/`click` action,
  hides hidden/password text, reads `Text.GetText`/`CharacterCount`/
  `GetCharacterAtOffset` (UTF-8), checks password text is `******`, sets caret,
  checks multi-selection (up to 4 non-overlapping ranges with add/set/remove/
  overlap rejection), widget text attributes (`family`, `size`, `weight`,
  `style`, `editable`, `readonly`, `language`), verifies `TextCaretMoved`/
  `TextSelectionChanged`/`TextChanged` D-Bus events, invokes
  `EditableText.SetTextContents`/`InsertText`/`DeleteText` and real clipboard
  `CopyText`/`CutText`/`PasteText` (verified with `xclip` and paste at
  offsets); accessible text replacement now queues one atomic kind-9 platform
  event carrying the final UTF-8 text (instead of backspace/character
  synthetic keystrokes racing the event loop), so `InsertText` stays
  deterministic under parallel load (two concurrent Linux accessibility gates
  on separate displays/TMPDIR both pass), checks `Cache` no longer produces
  dbind warnings, then invokes
  `DoAction(0)` and the fixture receives the button click:
  `linux-sprout-accessibility: ok`.
- **Windows MSAA + UIA provider gate:** `seed_gui_backend/windows.sd`
  implements `backend_test_accessibility_snapshot`/`_press` over the native
  Win32 controls through `sprout_win32.c` probes
  (`win32_test_accessibility_snapshot` enumerates visible widgets via
  `AccessibleObjectFromWindow`/`IAccessible` roles and names).
  `sprout_win32.c` also subclasses buttons and answers
  `WM_GETOBJECT`/`UiaRootObjectId` with a minimal native UIA provider
  (`IRawElementProviderSimple` + `IInvokeProvider` via
  `UiaReturnRawElementProvider`) exposing Button control type, name, enabled/
  focus properties, AutomationId `SeedUIAButton` and the Invoke pattern;
  `win32_test_accessibility_press` drives an `IUIAutomation` client
  (`CoCreateInstance(CLSID_CUIAutomation)`, `ElementFromHandle`,
  `GetCurrentPropertyValue(AutomationId)` asserting the custom provider,
  `GetCurrentPatternAs(UIA_InvokePatternId)` and `Invoke`).
  `gui_gates.sd windows-accessibility` builds `sprout_win32.dll` (linked with
  `-luiautomationcore`) and `libseed_gui_windows.dll`, runs
  `accessibility_gate.sd` on the interactive Windows desktop, checks the public
  UI5 semantic/IME wrappers, native MSAA snapshot (`role=button name=Open`,
  `role=label name=Explorer`, text controls, hidden filtered), presses
  "Open folder" through the custom UIA provider and receives the button click;
  the same provider now also exposes text/edit widgets through `IValueProvider`
  (AutomationId `SeedUIAEdit`, ValuePattern GetValue/SetValue/IsReadOnly).
  The gate compiles `uia_probe.sd` as a separate process, launches it with
  `CreateProcessW` while pumping the GUI message loop, and verifies the child
  `IUIAutomation` client reads the custom provider and sets the Win32 edit text
  to `uia-external` (the model reads it back):
  `PASS: public UI5 semantics/IME and native MSAA snapshot plus UIA provider invoke`,
  `PASS: external IUIAutomation ValuePattern SetValue/GetValue on Win32 edit`.
  `IValueProvider::SetValue` now captures old/new text and raises
  `UiaRaiseAutomationPropertyChangedEvent(..., UIA_ValueValuePropertyId, ...)`.
  The separate `uia_probe.exe` client registers an
  `IUIAutomationPropertyChangedEventHandler`, sets `uia-event-value`, pumps
  messages until the callback arrives, verifies the property/value and restores
  `uia-external`:
  `PASS: external IUIAutomation ValueChanged property event delivered`.
  The provider also implements a minimal `ITextProvider`/`ITextRangeProvider`
  (TextPattern: DocumentRange, GetSelection, GetVisibleRanges,
  RangeFromChild/Point, GetText, FindText, Select, Move/CompareEndpoints,
  bounding rectangles); the external probe finds `external` in
  `uia-external`, selects the range and verifies `GetSelection` returns
  `external`:
  `PASS: external IUIAutomation TextPattern range/selection probe`.
  Text attributes now return real values from the native control font/system
  colors (`FontName`, `FontSize`, `ForegroundColor`, `BackgroundColor`,
  `IsItalic`, `IsReadOnly`); `FindAttribute` matches them. `Select()` raises
  `UIA_Text_TextSelectionChangedEventId`, and the external client registers an
  `IUIAutomationEventHandler`, selects the found range, pumps messages and
  verifies the event before checking selected text:
  `PASS: external IUIAutomation TextPattern attributes and selection event`.
  `IValueProvider::SetValue` also raises `UIA_Text_TextChangedEventId`; a
  separate external client (`win32_uia_client_text_changed_probe`) registers an
  `IUIAutomationEventHandler` for TextChanged, sets `uia-text-event`, pumps
  messages until the event arrives and restores the prior text:
  `PASS: external IUIAutomation TextChanged event delivered`,
  `windows-sprout-accessibility: ok`.
  Full accessibility/IME matrix re-run: Linux `accessibility` and `ime`
  (`linux-sprout-accessibility: ok`, `linux-sprout-ime: ok`); macOS arm64 and
  x86-64 `accessibility` and `ime` (`macos-sprout-accessibility: ok`,
  `macos-sprout-ime: ok`); Windows `windows-accessibility` and `windows-gui`
  (MSAA/UIA plus IME context: `windows-sprout-accessibility: ok`,
  `windows-sprout-gui: ok`).
- **macOS NSAccessibility mapping:** `native/macos.m` SGView implements
  `accessibilityRole`/`Subrole`/`Label`/`Help`/`Value`/`Children`/`ActionNames`
  and `accessibilityPerformPress` (queues the native mouse event), with test
  probe hooks; the backend also syncs widget text as the accessibility value
  (masked for password fields). Value/label setters now post native
  `NSAccessibilityValueChangedNotification` and
  `NSAccessibilityTitleChangedNotification` (tracked by
  `sgp_test_accessibility_notifications`); the gate changes text and semantic
  label and requires notification counts to increase:
  `PASS: native NSAccessibility value/title notifications posted`.
  An external `ax_probe.sd` process now implements the real AXObserver client
  (`AXUIElementCreateApplication`, recursive AX label lookup,
  `AXObserverAddNotification(kAXValueChangedNotification)`, AX set value and
  CFRunLoop delivery check) and is spawned/pumped by
  `sgp_test_run_external_ax_probe`. On both Macs the probe is currently blocked
  by macOS TCC (`AXIsProcessTrusted()==false`, gate prints
  `SKIP: external AXObserver probe requires macOS Accessibility permission for
  the probe binary`); granting Accessibility permission to the probe binary or
  parent runner is required for the external PASS marker. VoiceOver observer
  clients remain to be validated;
  `gui_gates.sd accessibility` verifies
  the native tree (including `AXTextField` + `AXSecureTextField` subrole,
  `value=readyéか`, masked `value=******`, hidden filtering) and presses
  `Open folder` through NSAccessibility: `macos-sprout-accessibility: ok` on
  `macos-arm64` and `macos-x86-64`.
- **Windows native IMM32 IME gate:** `gui_gates.sd windows-ime` builds
  `sprout_win32.dll`/`libseed_gui_windows.dll`, compiles `ime_gate.sd` and runs
  its Windows branch on the interactive desktop. `win32_test_ime_begin` opens
  and verifies the native IMM32 context (`ImmGetContext`, `ImmSetOpenStatus`,
  `ImmSetCompositionWindow`/`ImmGetCompositionWindow` point round-trip) while
  the Seed model tracks pre-edit/cursor; `win32_test_ime_commit` cancels the
  context and delivers `WM_IME_CHAR` to the edit control (text `>` becomes
  `>x`); cancel clears the model/composition state. Evidence:
  `PASS: native Windows IMM32 context/position round-trip and WM_IME_CHAR commit`,
  `windows-sprout-ime: ok`. Limitation: without an installed/active system IME
  engine the HIMC does not retain `ImmSetCompositionString` text, so real
  engine pre-edit/commit strings remain open.
- **UI5C native IME composition + Linux production auto-detection:** Linux
  uses an IBus client in `native/linux_ime.inc`, routing key presses on
  editable widgets through the active IBus engine and queuing bounded
  pre-edit/commit events (platform kinds 5/6) into the widget event loop.
  With `SEED_IME` unset or `auto`, it auto-detects `XMODIFIERS` containing
  `@im=ibus` (or `IBUS_ADDRESS` with no conflicting `@im=` modifier);
  `SEED_IME=ibus` forces IBus and `SEED_IME=off|none` disables it.
  `gui_gates.sd ime` runs an isolated `ibus-daemon` with a tiny C engine
  fixture (`tests/seed_ime_engine.c`) and real X11 keys, exercising
  pre-edit ("あ", cursor 3), commit (">あ"), and Escape cancel through the
  public `gui_widget_ime_*` model; the gate now launches `ime_gate` with only
  `XMODIFIERS=@im=ibus` (no `SEED_IME`), proving the production auto-detect
  path. macOS SGView implements `NSTextInputClient`
  (`setMarkedText:selectedRange:replacementRange:`,
  `insertText:replacementRange:`, `unmarkText`, `hasMarkedText`,
  `markedRange`, etc.); with `SEED_IME=macos`, keyDown events on text widgets
  route through `interpretKeyEvents`; `gui_gates.sd ime` drives native
  marked text and a native key event on both architectures. Gates:
  `linux-sprout-ime: ok`, `macos-sprout-ime: ok`.
- Evidence: `seed-libs/gui_core/tests/gui_core_test.sd` prints `ok`; public
  wrappers are also exercised by the portable GUI gates and `gui_gates text`.

Still open in UI5: production system IME language engines beyond the fixture
IBus engine and
macOS marked-text/opt-in `interpretKeyEvents` gate; real
Orca session and rich per-run text attribute styling (multi-selection is capped
at 4 non-overlapping ranges; provider attributes are widget-level); full
NSAccessibility/VoiceOver notifications, text/selection interfaces on macOS and
an external AX client action; full Windows UI Automation provider mapping
for full TextPattern range units/attributes/multi-selection/multi-range
overlap semantics, list/edit patterns and additional UIA events beyond the
tested button InvokeProvider, edit ValuePattern/ValueChanged/TextChanged,
TextPattern attributes/selection event and MSAA snapshot; and one real
assistive-client action per desktop target (Linux external libatspi
action/text/editing/clipboard/events are met; macOS gate uses the in-process
NSAccessibility protocol because SSH lacks AX trust; Windows runs the native
MSAA default-action gate on the interactive desktop).
- **Exit:** text/semantics tests pass headlessly plus one real assistive-client
  action per desktop target (headless/public wrappers and partial platform
  mappings met; full exit remains open).

### UI6 — Native bridge

Status: two slices delivered.
- Clipboard: `seed-libs/gui_native_bridge` exposes bounded get/set (4096 valid
  UTF-8 bytes) over `gui_platform`; X11 CLIPBOARD selection and AppKit
  `NSPasteboard` are verified by
  `gui_gates.sd clipboard` on `linux-x86_64`,
  `macos-arm64` and `macos-x86-64` (real cross-process round-trip with
  `xclip`/`pbcopy`/`pbpaste`).
- Bounded dialogs: `gui_platform_dialog_input/password/select/quick_open` are
  implemented as modal X11/AppKit windows and wired through the shared backend
  `gui_dialog_*` wrappers. Evidence:
  `gui_gates.sd dialog` on Linux X11 (real `xdotool` typing, keys and mouse
  clicks), Wayland (headless compositor keyboard/pointer controls) and macOS
  (`NSApplication` queue keys plus the AppKit test click hook) passes on
  `linux-x86_64` (X11 and Wayland), `macos-arm64` and `macos-x86-64`.
  Input/password accept up to 2048 bytes; select/quick_open navigate a newline
  list with Up/Down/Enter, scroll a 12-row window, support case-insensitive
  ASCII-subsequence type-to-filter (UTF-8 bytes after ASCII; Backspace edits,
  an empty query shows all items, no-match keeps the dialog open), and a
  single mouse row click activates that row. The folder picker's rows accept
  mouse click selection/activation and the same type-to-filter over
  subdirectories (the fixed "Select this folder"/".." rows stay reachable;
  Backspace edits a non-empty filter and navigates to the parent when the
  filter is empty).

- Folder picker and bridge wrappers: `gui_native_bridge` now also wraps
  `native_bridge_dialog_input/password/select/quick_open` and
  `native_bridge_pick_folder`, and the shared Sprout backend calls the bridge
  for those operations. The modal folder picker was added to both X11 and
  AppKit shims; evidence is the dialog gates above (drives `Down Down Return
  Return` into a fixture tree `pick/alpha`, verifies `inside.txt`, then types
  `be` and returns `pick/beta` via `only_beta.txt`).
  Remaining limits: titles/prompts are bounded and the picker starts at
  `SPROUT_PICKER_DIR`/`HOME`.

The crash-recovery journal is delivered for the shared portable backend
(Linux X11/Wayland and macOS) and remains native on Windows; evidence is the
three-process recovery gates on Linux/macOS/Wayland. The Windows backend now
routes bounded dialogs, the folder picker and standalone clipboard through
`gui_native_bridge`: `seed_gui_backend/windows.sd` calls
`native_bridge_dialog_*`/`native_bridge_pick_folder`/`native_bridge_clipboard_*`,
`gui_platform/windows.sd` remembers the created Win32 main window as dialog
owner, and the public `gui_clipboard_get`/`gui_clipboard_set` wrappers consume
the bridge on Windows and the portable backend. Evidence: new
`gui_gates.sd windows-bridge` gate on the Windows lab host reports
`PASS: Windows gui_clipboard_get/set route through gui_native_bridge (UTF-8
and 4096-byte bound)`, `PASS: Windows dialogs route through gui_native_bridge
bounds`, `PASS: Windows native dialogs and folder picker open/cancel/confirm
via gui_native_bridge`, `PASS: plugin capability boundary, permissions and
platform views`, `plugin-boundary: ok`, and `windows-sprout-bridge: ok`
(interactive desktop task; the gate opens real modal dialogs/picker and uses
the bounded `win32_test_dialog_action` hook to cancel/confirm them).
The `gui_native_bridge` plugin/platform-view boundary is now delivered:
bounded capability masks (`CLIPBOARD_READ/WRITE`, `DIALOGS`, `PICKER`,
`PLATFORM_VIEW`, `TERMINAL`), plugin register/capabilities/unregister,
plugin-authorized service wrappers, plugin-owned native child platform views
with create/move/destroy, owner/platform checks and negative authorization
tests, plus terminal platform-view embedding
(`native_bridge_plugin_terminal_view_create/feed/readback/input/take_input`)
with 64 KiB output, 4 KiB feed and 2 KiB input bounds. Evidence:
`gui_gates.sd plugins` on Linux Xvfb (`linux-sprout-plugins: ok`) and
`gui_gates.sd windows-bridge` on Windows both run
`seed-libs/gui_native_bridge/tests/plugin_boundary_test.sd` (`PASS: plugin
capability boundary, permissions and platform views` and `PASS: plugin
terminal platform-view embedding, input/output bounds`). Plugin discovery and
policy sandbox are now delivered in the same boundary:
`native_bridge_plugin_policy_add_root/root_count`, `_plugin_discover`
(directory packages `<root>/<name>/plugin.manifest`, allowlisted existing
roots, 8 roots/32 packages/4 KiB manifest limits, UTF-8 and strict
`name`/`capabilities` parsing, duplicate-key/capability/name-mismatch
rejection, partial-state clear on failure), `_plugin_review`,
`_plugin_approve/deny` (approval bounded by manifest and known mask, deny
sticky, loaded plugins cannot be denied), and `_plugin_load/unload` (manifest
re-read and tamper check, handle revocation and owned child-view destruction).
Evidence: the same Linux (`linux-sprout-plugins: ok`) and Windows
(`windows-sprout-bridge: ok`) fixtures exercise malformed/oversized/tampered
manifests, denied/limited capabilities, allowlisted-root limits, load/unload
revocation and terminal/platform views. Real PTY/VT terminal platform-view
sessions are now delivered on Linux, Windows and macOS:
`native_bridge_plugin_terminal_view_start/resize/poll/screen/cursor/status/
stop` route `gui_platform_terminal_*` (Linux glibc `forkpty`/`execvp` via Seed
FFI; Windows dynamic kernel32 ConPTY through
`native/windows_terminal.inc`; macOS libSystem `forkpty`/`execvp`/`poll`/
`ioctl` in `native/macos.m`) into a bounded VT screen parser (UTF-8 cells,
CR/LF/BS/TAB, CSI cursor movement/erase/insert/delete, 200-line history,
alternate screen and OSC skip) and render visible rows into the native child
view. Input routes to the PTY while active; start/resize/poll/status/stop
reject foreign/revoked views, missing sessions, duplicate starts and invalid
grid/timeout bounds; stop/destroy/unregister close the child. Evidence:
`PASS: plugin terminal platform-view PTY/VT session, screen state and
lifecycle` from Linux (`linux-sprout-plugins: ok`, real `/bin/cat` and VT
erase/cursor assertions), macOS (`macos-sprout-plugins: ok` on `macmini`
arm64 and `macbook` x86-64, same fixture with real `/bin/cat`/VT assertions)
and Windows (`windows-sprout-bridge: ok`, existing
`sprout_process_fixture.c --terminal` ConPTY child plus input/exit lifecycle).
Bounded plugin archive installation is now delivered too:
`native_bridge_plugin_install_archive(root_slot, archive)` validates tar
checksums and UTF-8 paths (rejecting absolute/traversal/backslash/drive/dot,
symlink/hardlink/non-file entries, duplicate files, truncation, >32 files,
>64 KiB per file and >256 KiB total), extracts into a temporary directory under
the allowlisted root, requires a parseable `plugin.manifest`, refuses to
overwrite an existing package and atomically renames the package into place,
cleaning temporary files on failure. Evidence:
`PASS: plugin archive extraction, traversal/type/checksum/size/install policy`
in Linux (`linux-sprout-plugins: ok`), Windows (`windows-sprout-bridge: ok`)
and macOS (`macos-sprout-plugins: ok` on `macmini` and `macbook`).
Dedicated terminal style pixels are now rendered too: underline and strike
paint 1px foreground runs, dim blends 50% toward background, and blink cells
follow `terminal_view_set_blink_phase(0|1)` deterministically (hidden phase
suppresses text/underline/strike). Evidence:
`PASS: plugin terminal platform-view underline/strike/blink/dim pixel styles`
in Linux (`linux-sprout-plugins: ok`), Windows (`windows-sprout-bridge: ok`)
and macOS (`macos-sprout-plugins: ok` on `macmini` and `macbook`). Kernel-level
worker confinement is now applied by the spawner on all three hosts through
fail-closed `gui_platform_terminal_start_confined` (no unconfined fallback):
Linux locks the forkpty child with Landlock before `execvp`, macOS runs the
worker through the dedicated Seed Seatbelt launcher
(`macos_sandbox_launcher.sd` selected via `SEED_SANDBOX_LAUNCHER`), and Windows
creates a unique AppContainer profile, grants ACLs on root/control/program and
ancestor traverse, records every modified path and revokes the SID with
`REVOKE_ACCESS` on release or startup failure (verified by `icacls` before/after
equality), and confines the ConPTY child in a Job Object (kill-on-close, single
active process, UI restrictions) before resuming it. Windows also reports
`PASS: plugin sandbox AppContainer ACLs restored on release`.
The adversarial worker's `op=raw_read` bypasses cooperative checks and still
gets `kernel denied` for escaped reads and for reads without `FS_READ`:
`PASS: plugin sandbox kernel confinement denies escaped reads` in Linux
(`linux-sprout-plugins: ok`), Windows (`windows-sprout-bridge: ok`) and macOS
(`macos-sprout-plugins: ok` on `macmini` and `macbook` arm64/x86-64). System
allowlists still permit reading OS runtime paths and the program directory
needed to execute the worker; data secrets must not live there.
Process-isolated plugin capability execution is now delivered through
`native_bridge_plugin_sandbox_run`: the host stages a bounded request/response
under an allowlisted root, spawns a separate OS child with
`--root/--capabilities/--request/--response`, enforces timeout kill, parses
bounded OK/ERR replies and cleans temp state; the worker fixture enforces file
root/capability policy outside the host and rejects traversal, absolute paths,
backslash paths, denied capabilities and unsupported operations. Evidence:
`PASS: plugin process-isolated sandbox worker allowlisted file/capability
broker` in Linux (`linux-sprout-plugins: ok`), Windows
(`windows-sprout-bridge: ok`) and macOS (`macos-sprout-plugins: ok` on
`macmini` and `macbook`). Kernel-enforced spawner confinement is delivered as
above; Ed25519 archive and worker signatures plus in-process key revocation
are delivered below, while persistent key distribution/rotation remains open.
Plugin archive lifecycle now also covers Zstandard compression and
upgrade/remove: `native_bridge_plugin_install_archive` detects the zstd magic
and decodes through the in-repo `zstd` package with the same 512 KiB/entry
bounds, `native_bridge_plugin_upgrade_archive` requires an installed package
and swaps via a backup directory with rollback plus old-tree removal, and
`native_bridge_plugin_remove` rejects invalid roots/names, missing packages
and loaded plugins before recursively removing the package. Evidence:
`PASS: plugin archive zstd compression, atomic upgrade and safe removal` in
Linux (`linux-sprout-plugins: ok`), Windows (`windows-sprout-bridge: ok`) and
macOS (`macos-sprout-plugins: ok` on `macmini` and `macbook`).
Plugin archive authenticity and safe tree operations now also cover Ed25519
public-key signatures, symlink validation and rollback: `_policy_add_public_key`
pins up to 16 Ed25519 keys (32-byte hex), `_install_signed_archive` and
`_upgrade_signed_archive` verify 64-byte signatures over raw archive bytes
before extraction, and malformed/tampered/untrusted signatures fail closed.
`gui_platform_path_lstat_kind` (lstat on Linux/macOS, reparse-point detection on
Windows) rejects symlink package targets, symlink parents and symlinked
manifests; recursive remove unlinks symlink entries without following them;
`gui_platform_path_delete_allowed` preflights POSIX write/execute permissions
and Windows read-only/DELETE access, and upgrade rolls back to the previous
package before deleting anything when the old tree is symlinked or not
removable. `_policy_remove_public_key` revokes a trusted key for both archives
and workers (re-adding restores trust), and `_sandbox_run_signed(...,
signature_hex)` verifies worker file bytes under the `seed-plugin-worker-v1\n`
domain prefix before spawning. `_policy_save_keyring`/`_policy_load_keyring`
persist trusted keys and digests in a versioned `seed-keyring-v1` file, with
empty keyring clearing trust, key rotation via rotated keyring and fail-closed
validation of version/duplicates/malformed entries.
`_policy_load_signed_keyring` verifies Ed25519 over
`seed-plugin-keyring-v1\n` plus keyring bytes with current trusted keys before
applying, enabling signed old-key-to-new-key rotation chains. Keyrings carry a
monotonic `generation=<n>` field (save writes the current generation;
`_policy_keyring_generation` reports it) and signed loads require a strictly
greater generation, rejecting replay with `plugin keyring generation is stale`;
`_policy_save_keyring_floor`/`_policy_load_keyring_floor` persist the generation
watermark for host preload after restart (loading an older floor never lowers
the watermark). Evidence:
`PASS: plugin archive Ed25519 signature pinning and verified install/upgrade`,
`PASS: plugin worker Ed25519 signature verification before spawn`,
`PASS: plugin policy public key revocation blocks archives and workers`,
`PASS: plugin keyring persistence and key rotation`,
`PASS: plugin signed keyring distribution and rotation`,
`PASS: plugin upgrade rollback restores previous package on commit failure` and
`PASS: plugin symlink paths rejected and outside files preserved` in Linux
(`linux-sprout-plugins: ok`), Windows (`windows-sprout-bridge: ok`) and macOS
(`macos-sprout-plugins: ok` on `macmini` and `macbook`).
The VT terminal parity slice is delivered at the platform-view model boundary:
wide/emoji grapheme cells occupy two columns with continuation cells
(combining marks, ZWJ families, regional-indicator flags, wrap-at-last-column);
SGR tracks bold/dim/italic/underline/blink/inverse/hidden/strike, indexed and
truecolor fg/bg (plus resets); DECSTBM sets scroll margins with CSI S/T and
margins-aware LF/RI/insert/delete; `terminal_view_cell_text/attr/width/selected`
and `terminal_view_selection_set/clear/text` expose cells and normalized
selections. Evidence: `PASS: plugin terminal platform-view VT wide/emoji, SGR,
scroll-region and selection parity` in Linux (`linux-sprout-plugins: ok`),
Windows (`windows-sprout-bridge: ok`) and macOS (`macos-sprout-plugins: ok` on
`macmini` and `macbook`). Native pixel rendering of terminal SGR colors and
selection highlights is now delivered too through
`gui_platform_window_fill_rect`/`gui_platform_window_text_rgb` (packed FFI
geometry/color/text; X11, Wayland, Win32 WM_PAINT and AppKit SGView paths) and
the bridge VT renderer paints per-run backgrounds/foregrounds, inverse/hidden
attributes and selection highlights (`0x264F78`), with `_terminal_view_pixel`
readback. Evidence: `PASS: plugin terminal platform-view native SGR/selection
pixel rendering` in Linux (`linux-sprout-plugins: ok`), Windows
(`windows-sprout-bridge: ok`) and macOS (`macos-sprout-plugins: ok` on
`macmini` and `macbook`). Spawner kernel confinement is delivered above
(Landlock on Linux, Seatbelt launcher on macOS, AppContainer/ACL/Job Object on
Windows); Ed25519 signed archives and workers, in-process key revocation,
symlink validation, preflight upgrade rollback and Windows AppContainer ACL
cleanup are delivered above. Backup cleanup failure recovery is delivered:
`_plugin_recover(root_slot)` sweeps leftover `.seed-backup-*` directories,
restoring an intact backup when the package target is missing (interrupted
swap) and preflight-checking/removing partial backups when the new package is
installed; a bounded delete-limit test hook simulates an I/O failure mid-cleanup
(`PASS: plugin backup cleanup failure recovery and interrupted swap restore` on
Linux, Windows and both Macs). Persistent key distribution/rotation now also
has signed keyring distribution, generation floor and pinned-key initial trust
bootstrap: `_policy_bootstrap_keyring(pinned_key_hex, content, signature_hex)`
accepts only an empty trust store, verifies the pinned Ed25519 signature over
`seed-plugin-bootstrap-v1\n` + keyring bytes and requires a non-empty keyring
with a strictly newer generation; `_policy_receive_signed_keyring(content,
signature_hex)` applies the same old-key-signed rotation checks to keyring
bytes from any transport without filesystem access
(`PASS: plugin keyring pinned bootstrap and signed transport` on Linux, Windows
and both Macs). Full archive PKI (network transport, X.509/CRL/OCSP) remains mostly outside
this bounded UI6 boundary, but `seed-libs/x509` now parses CRLs (issuer,
thisUpdate/nextUpdate, revoked serial list) and verifies their signature with
the issuing CA (`x509_crl_verify`), tested against an openssl-generated CRL. Chain
validation starts with pairwise primitives: `x509_issued_by` (name link,
issuer time window, CA basicConstraints/pathLen, signature) and
`x509_chain_ok` (leaf window plus that step), tested leaf-to-CA. OCSP is
read too: `x509_ocsp_parse` (successful response only, SingleResponse serial,
status good/revoked/unknown, this/next update), `x509_ocsp_status` (status for
a serial) and `x509_ocsp_verify` (responder signature), tested against an
openssl-generated response. The keyring now binds a CA-signed certificate to a
trusted plugin key (`_policy_bind_certificate`) and applies CRL/OCSP answers
to it (`_policy_apply_crl`/`_policy_apply_ocsp`), dropping revoked keys.
Serial bindings persist in the saved keyring (`serial=<key>:<serial>` lines)
and survive a save/clear/load round-trip. Multi-level chain validation
(`x509_chain_validate` over concatenated DER with accumulated pathLen policy)
is tested leaf/intermediate/root, including a pathLen violation. Delegated OCSP
responders are tested too (response verified by the responder certificate,
which is CA-issued, and refused against the CA key), and self-issued
intermediates no longer count for pathLen. The OCSPSigning EKU is parsed and
`x509_ocsp_authorized` accepts the CA itself or a responder carrying it; the
keyring OCSP path enforces it for the CA responder. The keyring also exposes
`_policy_apply_ocsp_delegated(ca, responder, ocsp)`, which requires the
responder to be CA-issued, to carry the OCSPSigning EKU and to sign the
answer, tested end to end. The CA used for CRL/OCSP can be pinned by certificate SHA-256
(`_policy_pin_ca`): a mismatching CA is refused before any revocation answer is
applied, tested with a wrong and the right fingerprint. The CA file may also be a chain (anchor first): the
pin applies to the root, the chain is validated, and CRL/OCSP answers are
checked against the intermediate, tested with a pinned root and an
intermediate-signed CRL.
Keyring revocation by CRL still needs a certificate-backed model for plugin
keys: the keyring stores raw public keys, which a CRL serial cannot name.

- Promote Sprout's folder picker, plain-text clipboard and bounded dialogs
  (including the Linux stubs), plugin/platform-view boundary behind
  `gui_native_bridge`.
- **Exit:** one native service works from Sprout on Windows and Linux (met for
  clipboard/dialogs/picker through the public `gui_clipboard_*` and
  `gui_dialog_*` wrappers on Windows and Linux, and for the bounded
  plugin/platform-view capability boundary on both hosts).

### UI7 — Mobile backends (only after `roadmap-mobile.md` MP4)

- `gui_backend_android` before `gui_backend_ios`; iOS needs the Xcode slice.
- **Exit:** Seed Garden renders through the same `gui_core` tree on the named target.

## Non-goals

- GTK/AppKit/WinUI wrappers as the component model.
- WebView parity (that is `roadmap-desktop.md`).
- Game rendering (that is `roadmap-game.md`).
- A full widget catalogue before text, input and accessibility.
- Hot reload before correctness.

## Risks

| Risk | Mitigation |
|---|---|
| Sprout workbench stays Windows-shaped | Linux/public-API slices are now real; keep every new feature behind `seed_gui_backend` + `gui_platform` |
| Windows gate assumed from typecheck | UI2b requires a Windows run; mark claims accordingly |
| Event stream mixes commands with input | UI0A classification; move command codes to explicit dispatch in a later slice |
| Renderer-neutral claim untested | Direct Xft drawing is documented as a slice limit; add the display-list gate |
| Text shaping underestimated | Xft/fontconfig minimum now; keep shaping/IME in UI5 with measurements |
| Accessibility retrofitted | Semantics remain in the contract plan before UI5; UI3 does not claim it |
| Backend churn | `gui_platform` is the stable edge; backends stay scalar shims |
| No closures makes dispatch awkward | Messages + IDs + explicit dispatch, proven in `gui_core` |
| Mobile scope expands too early | UI7 requires MP4 and a named Seed Garden slice |
