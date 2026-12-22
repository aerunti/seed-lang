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

Correction (2026-12-21): generic GUI first, Sprout second. The normative
contract is `seed-libs/gui_core/GUI_SPEC.md`: `gui_core`/`gui_text`/
`gui_platform` are Seed packages; per-target backends are thin translations
that follow the contract. `sprout_win32.c` is frozen legacy reference only —
it is not a backend, it must not grow, and product logic must not accumulate
there. Sprout features land only after the generic contract exists and has a
headless test.

Restart (2026-12-22): the full workbench was archived as
`seed-apps/sprout-old` and `seed-apps/sprout` restarted as a small
cross-platform notepad that grows back toward the workbench scope. The
app-facing GUI layer moved to `seed-libs/gui_app` (public `gui_*` API plus the
shared Linux/macOS backend) so the new app does not depend on the archived
tree; the Windows backend stays with the frozen legacy shim until the neutral
backend owns region/layout.

Shell layout resolved (2026-12-22): `sprout_win32.c` still owns the workbench
regions (a region pane must be a direct child of the main window), but layout
no longer depends on its tree. The workbench shell is arranged by window-level
grouped stacks: a rows group for top bar, body slot, terminal and status, and a
columns group inside an invisible layout-only slot for activity, explorer,
editor, editor split and the right panel. Region sizes are read from the
`gui_core` model, and the neutral Windows backend measures the shim's main
window through a raw client-extent query, so the frozen shim is not grown.
`windows-workbench` validates it; the remaining native gap is replacing the
shim's region/focus ownership entirely.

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
| `seed-libs/gui_platform/src/gui_backend_android.sd` | pure-Seed UI7 Android backend over `gui_core`/`gui_mobile`: surface/lifecycle/touch/key/IME frame draining, tap focus/activate semantics and tree render checksum |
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

- Production IME coverage beyond the UI5C IBus/marked-text gates, further
  real-content Orca item/tree navigation (button, entry and named list widget
  focus are delivered) and remaining AT-SPI text attribute coverage
  (role/name/state/action, Text/EditableText including clipboard and
  multi-selection, widget attributes including direction/wrap-mode/
  justification, per-run font/decoration attributes, Cache and
  text/caret/selection events are delivered in UI5B), full terminal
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
  and `editor_gate.sd` (shared editor surface + completion accept key).
- Wayland multi-window: `tests/wayland_headless.c` records xdg_toplevel titles
  and accepts title-targeted `focus <title>`, `pointer <title> x y` and
  `resize <title> w h` control commands (legacy top-window forms still work).
  `gui_gates.sd wayland` runs `multiwindow_gate.sd` with
  `SPROUT_MULTI_RESIZE=1`: compositor focus drives `key a`/`key b` into the
  independently focused windows A/B, title-targeted clicks exercise queued
  cross-window delivery and close lifecycle, and resizing window A by title
  (`resize Sprout Multi Window A 500 280`) applies only A's configure
  (`RESIZE_OK window_a=500x280 probe_a=482 probe_b_unchanged=8`), even though
  B was mapped last. Evidence: `PASS: multi-window event routing, focus,
  queueing and close lifecycle` and `linux-sprout-wayland: ok`; the X11
  multiwindow gate still prints `linux-sprout-multiwindow: ok`. Re-ran after
  the latest shared updates: `linux-sprout-wayland: ok`.

Still open in UI3b: production compositor builds (Weston was unavailable in
the Void repo due to a libdisplay-info SONAME mismatch and was replaced by the
headless compositor with a synthetic virtual-input control FIFO); packaging
and real compositor evidence remain open.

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
Final revalidation on both hosts passed `gui`, `accessibility` and `ime`
(`macos-sprout-gui: ok`, `macos-sprout-accessibility: ok`,
`macos-sprout-ime: ok`); per-run bold/italic AX flags use stable
`AXFontBold`/`AXFontItalic` keys so the shim compiles with the macOS 14 SDK.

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
  states, action bits, (for text/password widgets) exposed text with masked
  password content and caret position, and bounded per-run `GuiTextStyle`
  ranges (family/size/weight/style/underline/strikethrough) on
  create/move/show/focus/label/readonly/typing/style changes; text replacement
  clears stale runs. Button
  `DoAction(0)` queues a native click into the event loop. Evidence:
  `seed-apps/sprout/tests/gui_gates.sd accessibility` runs
  `accessibility_gate.sd` under Xvfb + `dbus-run-session` and drives the real
  accessibility bus from `atspi_probe.sd` (Seed FFI over libatspi/libdbus): finds roles
  `button`/`label`/`entry`/`password text`, checks names/states/`click` action,
  hides hidden/password text, reads `Text.GetText`/`CharacterCount`/
  `GetCharacterAtOffset` (UTF-8), checks password text is `******`, sets caret,
  checks multi-selection (up to 4 non-overlapping ranges with add/set/remove/
  overlap rejection), widget-level and per-run text attributes (`family`,
  `size`, `weight`, `style`, `underline`, `strikethrough`, `text-position`,
  `fg-color`, `bg-color`, `direction`, `wrap-mode`, `justification`,
  `editable`, `readonly`, `language`) including
  `Text.GetAttributes`/`GetAttributeRun`/
  `Text.GetAttributeValue` boundaries for styled [0,5) vs plain [5,7)
  (`ATSPI_LAYOUT_ATTRS direction=ltr wrap-mode=word justification=left`,
  `ATSPI_ATTR_RUN family=DejaVu Sans Mono size=14 weight=700
  style=italic-underline-strikethrough-superscript underline=single
  strikethrough=true position=super fg-color=#ff0000 bg-color=#0000ff
  start=0 end=5 plain_start=5 plain_end=7 plain_weight=400 plain_underline=none
  plain_strikethrough=false`), verifies `TextCaretMoved`/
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
  `linux-sprout-accessibility: ok`. List/tab items are now exposed as
  `list item` child nodes via `gui_platform_window_accessible_items` with
  names, row bounds, `SELECTABLE`/`SELECTED` states and stable synthetic node
  paths; containers implement AT-SPI `Selection`
  (`NSelectedChildren`/`GetSelectedChild`/`IsChildSelected`, plus
  `SelectChild`/`ClearSelection`/`SelectAll` routed through kind-13 platform
  requests to the model, `gui_core_list_clear_selection` and
  `gui_core_list_select_all`), selection updates emit `StateChanged`
  (`selected`) and `SelectionChanged`, and focused list/tab widgets handle real
  Up/Down keys
  plus Enter activation (`GUI_EVENT_LIST_ACTIVATE`). Virtual list items expose
  AT-SPI Action `activate`; `DoAction(0)` queues kind 14, selects the item,
  posts `GUI_EVENT_LIST_ACTIVATE` and resyncs. The probe asserts
  `ATSPI_LIST_ITEMS count=3 names=alpha.txt,beta.md,gamma.rs
  selected=alpha.txt`, `ATSPI_LIST_SELECTION count=1 name=alpha.txt`,
  `ATSPI_SELECTION_MUTATION select=beta.md clear=1 restore=alpha.txt` and
  `ATSPI_LIST_ACTIVATION item=gamma.rs action=activate selected=gamma.rs
  restore=alpha.txt`, and `ATSPI_LIST_SELECT_ALL count=3
  names=alpha.txt,beta.md,gamma.rs restore=alpha.txt`. Checkable buttons sync
  `checkable`/`checked` to AT-SPI states `CHECKABLE` (41)/`CHECKED` (4) with
  `StateChanged` `checkable`/`checked` details; `DoAction(0)` runs
  `gui_core_widget_activate`, toggles the native checked state and resyncs
  accessibility. On Linux the `Option` fixture starts checked, the external
  probe asserts `ATSPI_TOGGLE role=button name=Option checkable=1 checked=1->0
  action=click`, and the gate confirms `gui_widget_is_checked` is false:
  `PASS: native AT-SPI toggle click syncs gui_core checked state`. The same
  Linux fixture sets `labeled_by`/`described_by`/`flows_to`/`controller_for`
  relations; `Accessible.GetRelationSet` exposes both directions and the probe
  validates
  `ATSPI_RELATIONS labelled_by=Notes field label_for=Notes described_by=Notes help description_for=Notes flows_from=Notes field flows_to=Notes controller_for=Ready status controlled_by=Option`.
  AT-SPI `Component.GrabFocus` on `Option` queues a kind-12 focus request through
  `portable_apply_focus_target`, updating `gui_core` focus/native X focus and
  accessibility state; the probe verifies
  `ATSPI_FOCUS_ACTION role=button name=Option focused=1`. Component
  `GetAccessibleAtPoint` resolves the deepest visible node containing a point
  in screen/window/parent coordinates and returns its D-Bus path; querying the
  center of `Option` yields
  `ATSPI_POINT_HIT name=Option role=button`. Component `GetExtents`,
  `GetPosition`, `Contains` and `GetAccessibleAtPoint` share the
  screen/window/parent coordinate conversion; a nested fixture panel at
  (`50,60`) with a `30x10` target at (`10,20`) verifies parent/window/screen
  geometry, positions, size and inside/outside `Contains` hits:
  `ATSPI_COMPONENT_GEOMETRY parent=10,20,30,10 window=60,80,30,10 screen_offset=0,0 contains=1`.
  Synthetic list-item bounds are list-relative (`x=0`, `y=index*18`,
  `height=18`), fixing double-offset extents and enabling item-level
  `Component.Contains`/`GetAccessibleAtPoint`; the probe verifies
  `ATSPI_ITEM_GEOMETRY name=gamma.rs x=list_y+36 height=18 hit=gamma.rs`.
  `Component.SetPosition`/`SetSize`/`SetExtents` convert the requested frame
  to parent-relative bounds and queue kind-16/17 requests that update
  `gui_core_widget_set_bounds`, move the native widget and resync
  accessibility; moving a label through `PARENT`/`WINDOW` transforms and
  restoring it yields:
  `ATSPI_COMPONENT_TRANSFORM position=30,40,25,12 size=30,40,50,22 extents=50,60,35,18 restore=100,10,25,12`.
  `Component.ScrollTo`/`ScrollToPoint` now scroll text widgets in both axes:
  `TOP_LEFT` → line 0/column 0, `BOTTOM_RIGHT` → last line/rightmost column,
  `TOP_EDGE`/`BOTTOM_EDGE` preserve the column, `LEFT_EDGE`/`RIGHT_EDGE`
  preserve the line, `ANYWHERE` → caret line/column, and `ScrollToPoint` maps
  the requested frame's x/y to column/line; visible non-text widgets return
  true as an already-visible no-op and invalid types/frames return false. The
  probe verifies bottom (`+0`), top (`+64`), point line 3 (`+16`), visible
  `Option` and invalid arguments:
  `ATSPI_COMPONENT_SCROLL bottom=0 top=64 point=16 visible=1 invalid=0`.
  A 36-column `HScroll text` widget (80 px wide, 9 visible columns) verifies
  `RIGHT_EDGE` (`+24`), `LEFT_EDGE` (`+240`), `ScrollToPoint` column 20
  (`+64`) and `Text.ScrollSubstringTo` column 30 (`+64`):
  `ATSPI_TEXT_HSCROLL initial=240 right=24 left=240 point=64 substring=64`.
  Limits: top-level window transforms are rejected.
  Text `GetCharacterExtents`/`GetRangeExtents`/`GetOffsetAtPoint` now account for
  screen/window/parent coordinates with the provider grid, verified by
  `ATSPI_TEXT_GEOMETRY char=8x16 range=40 offset=2`; extents remain a
  fixed 8x16 grid approximation rather than shaped font metrics. Text
  `GetBoundedRanges` groups consecutive character cells intersecting the
  requested rectangle using `NONE`/`MIN`/`MAX`/`BOTH` clip types and returns
  `(iisv)` start/end/content ranges; the external probe (raw libdbus because
  libatspi's wrapper exceeds the six-argument Seed FFI limit) verifies
  `ATSPI_BOUNDED_RANGES none=0-3:rea min=1-3:ea max=0-2:re both=1-2:e`.
  Multiline geometry tracks `\n`/`\r\n` lines and provider scroll offsets
  (`scroll_top`/`scroll_left`). `Text.ScrollSubstringTo`/`ScrollSubstringToPoint`
  validate range/kind and queue a kind-15 line/column scroll request; the
  portable backend applies vertical and horizontal scrolling, redraws and
  resynchronizes the provider. A six-line `Scroll text` widget verifies line 4
  moving from `+64` to `+16` and back to line 0 at `+0`, with invalid
  ranges/kinds rejected:
  `ATSPI_TEXT_SCROLL before=64 after=16 point=0 invalid=0`
  (`ScrollSubstringToPoint` converts the requested point to widget-local
  offsets and queues a clamped kind-18 absolute scroll request so the
  substring start line/column appears at that point; probe verifies
  `ATSPI_TEXT_SCROLL_POINT x=16 y=0`). `Text.GetStringAtOffset` now computes real `CHAR`/`WORD`/`SENTENCE`/
  `LINE`/`PARAGRAPH` ranges over a punctuation/newline/blank-line fixture,
  verified by
  `ATSPI_TEXT_GRANULARITY char=G word=Gamma sentence=Gamma delta! line=Second line? End paragraph=Third para para0=0:41`.
  Legacy `GetTextAtOffset`/`GetTextBeforeOffset`/`GetTextAfterOffset` compute
  real boundary lists for `CHAR`, `WORD_START`/`WORD_END`,
  `SENTENCE_START`/`SENTENCE_END` and `LINE_START`/`LINE_END`, verified by
  `ATSPI_TEXT_BOUNDARIES at_word=12:18 before_word=6:12 after_word=18:25 sentence_at=12:25 sentence_before=0:11 after_sentence=25:38 line_at=25:42 line_end=24:41 char=14:15 char_before=13:14 char_after=14:15`.
  `Accessible.GetAttributes` now returns real object attributes
  (`toolkit=Seed`, `toolkit-version=1.0`, `id=seed-<xid>`,
  `class=Seed<Role>`, `role`, `readonly`/`editable` for text/password,
  `live=polite` for status, configured `language`), verified by
  `ATSPI_OBJECT_ATTRIBUTES toolkit=Seed class=SeedText role=textbox readonly=false editable=true language=seed status_live=polite password_class=SeedPassword list_class=SeedList`.
- **Real Orca session (Linux):** `native/linux.c` tracks X `FocusIn`/`FocusOut`
  and focus requests to mark the top-level window active, and
  `linux_accessibility.inc` exposes AT-SPI `ACTIVE` plus `StateChanged` events
  (`active`, `focusable`, `focused`, `showing`, `visible`, `editable`,
  `read-only`, `selectable`, `enabled`, `sensitive`, `checked`, `checkable`). `gui_gates.sd orca` runs
  real Orca 48.6 under Xvfb + `dbus-run-session` with `accessibility_gate.sd`:
  a control file focuses the `Open folder` button, the `Notes` entry and a
  labeled `Files` list widget, then sends real X11 `Down`, `Up`, `Down` keys
  (`xdotool`): `alpha.txt` → `beta.md` → `alpha.txt` → `beta.md` (the fixture
  receives `GUI_EVENT_LIST_SELECTION` and asserts the selected item for each
  key); after shutdown, the gate validates Orca's flushed speech log. Evidence
  on `linux-x86_64`: `SPEECH OUTPUT: 'Sprout Accessibility Gate quadro'`,
  `'Open folder botão.'`, `'Notes entrada readyéか.'`, `'Scratch notes.'`,
  `'Files Lista com 3 itens'`, `'alpha.txt.'`, `'beta.md.'` (repeated on
  Up/Down), then sends real `Return`; the fixture receives
  `GUI_EVENT_LIST_ACTIVATE` and prints `ORCA_ACTIVATED_BETA`; marker
  `ORCA_SESSION_OK title=1 button=1 notes=1 text=1 list=1 item=beta.md
  activate=1 up=alpha.txt` and `linux-sprout-orca: ok`. The existing
  `accessibility` gate still prints `linux-sprout-accessibility: ok`. Limits:
  the gate drives Down/Up/Return; mutating Selection/list-item activation and
  multi-selection requests are implemented on Linux X11, macOS and Windows
  (Windows native ListBox uses `LBS_EXTENDEDSEL` and
  `backend_list_select_all`/`win32_list_select_all`).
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
  `windows-sprout-accessibility: ok`. Native edit mutations in the shared
  text-provider subclass (`WM_CHAR`/`WM_PASTE`/`WM_CUT`/`WM_CLEAR`/
  `WM_UNDO`/`WM_SETTEXT`/`EM_REPLACESEL`/`WM_IME_CHAR` and Backspace/Delete)
  now compare pre/post text lengths and bounded text and raise both
  `UIA_Text_TextChangedEventId` and `UIA_ValueValuePropertyId`
  property-changed events; `ValuePattern.SetValue` shares the `WM_SETTEXT`
  path. `win32_uia_client_native_edit_probe` sends a real `WM_CHAR` to the
  edit, registers both handlers, verifies the event value matches the new
  text and restores via `WM_SETTEXT`:
  `PASS: external IUIAutomation native edit TextChanged and ValueChanged events`.
  Providers cache `last_sel_start`/`last_sel_end` and the subclass compares
  native selection after edit/key/mouse/focus messages, raising
  `UIA_Text_TextSelectionChangedEventId` on native selection moves; the same
  probe also registers that event and requires it after `WM_CHAR`:
  `PASS: external IUIAutomation native edit TextSelectionChanged event`.
  Limits: text comparison uses a bounded 64 KiB prefix plus length, so
  same-length replacements beyond that prefix may not raise events.
  Per-run `GuiTextStyle` runs now sync from `seed_gui_backend/windows.sd`
  through `gui_platform_window_accessible_styles`/`win32_window_accessible_styles`
  into the UIA provider; runs are validated against the edit text and stored
  as UTF-16 offsets, `ITextRangeProvider::GetAttributeValue` returns per-run
  `FontName`/`FontSize`/`FontWeight`/`IsItalic`/`UnderlineStyle`/`StrikethroughStyle`/`IsSuperscript`/`IsSubscript`/`ForegroundColor`/`BackgroundColor`
  overrides while plain ranges keep the native control font, and
  `WM_SETTEXT`/`ValuePattern.SetValue` clear stale runs. The same packed styles
  are now rendered natively in RichEdit via `CHARFORMAT2W` (font family/size,
  bold, italic/oblique, underline, strikethrough, superscript/subscript,
  foreground/background colors) with base-format restore on clear; the Windows
  GUI smoke paints `RED BLUE` runs and scans `PrintWindow` pixels for red text
  and blue background:
  `PASS: native RichEdit per-run text styles and colors rendered`. Secondary
  ranges from provider-side multi-selection are also painted natively:
  `seed_uia_apply_secondary_highlights` reapplies base/run styles and applies
  `COLOR_HIGHLIGHT`/`COLOR_HIGHLIGHTTEXT` `CHARFORMAT2W` to non-primary ranges,
  restored when selection collapses to one caret or native input/WM_SETTEXT
  clears multi-selection; the smoke check captures `PrintWindow` pixels before
  and after clearing:
  `PASS: native RichEdit secondary multi-selection highlight rendered`.
  Multi-caret support is now delivered for degenerate selections: when the
  provider holds only degenerate ranges, `AddToSelection` adds distinct
  sorted carets (up to 4), `RemoveFromSelection` removes matching carets,
  printable `WM_CHAR`/`WM_IME_CHAR` and `WM_PASTE` insert at every caret in
  descending order (`WM_CUT` is a no-op for degenerate carets) and
  Backspace/Delete remove one character per caret with deduped survivor
  positions, raising a single `ValueChanged`/`TextChanged` pair per batch;
  secondary carets are painted during `WM_PAINT`/`WM_PRINTCLIENT`/`WM_PRINT`
  via `EM_POSFROMCHAR` while the native caret remains primary:
  `PASS: native RichEdit secondary multi-caret rendered`. The external range
  probe collapses to a caret, adds a second after `beta`, types `~`, sends
  `VK_BACK`, sends IME `@` and restores, then snapshots the clipboard, sets
  `XY`, sends `WM_PASTE` (`XYalpha betaXY...`), verifies `WM_UNDO` restores
  text and 2 carets, restores the clipboard, types `~` and verifies a second
  `WM_UNDO` restores the original text/carets:
  `PASS: external IUIAutomation multi-caret add/type/backspace`,
  `PASS: external IUIAutomation multi-caret paste/IME`,
  `PASS: external IUIAutomation multi-caret undo`,
  `PASS: external IUIAutomation multi-caret redo` (after undo, `EM_REDO`
  restores `~alpha beta~...`/2 carets and a further `WM_UNDO` restores the
  original). Arbitrary non-degenerate ranges are also edited in batch:
  typing/IME/paste replaces each selected range in descending order and
  collapses selections to carets, while Backspace/Delete removes each
  selected range (or adjacent char for degenerate carets) through
  sorted/merged deletion intervals; snapshots store full selection ranges so
  `WM_UNDO`/`EM_REDO` restore ranges as well. The range probe selects
  `alpha`+`beta`, types `Z` (`Z Z...`), undoes/redoes/undoes, Backspaces both
  ranges (` \r\n...`) and undoes back to both ranges:
  `PASS: external IUIAutomation multi-range replace/remove`.
  `ITextRangeProvider::GetBoundingRectangles` now computes real per-line
  screen rectangles for RichEdit using `EM_EXLINEFROMCHAR`/`EM_LINEINDEX`/
  `EM_LINELENGTH`/`EM_POSFROMCHAR`/`ClientToScreen` and control font line
  height (non-RichEdit falls back to window rect); the probe verifies the
  `alpha` range rect is inside the edit, positive-sized and narrower than 80%
  of the window:
  `PASS: external IUIAutomation TextPattern bounding rectangles geometry`.
  `ITextProvider::RangeFromPoint` now converts the screen point via
  `ScreenToClient`, hit-tests with `EM_CHARFROMPOS`, clamps to text length and
  returns a degenerate range; the probe uses the center of the `alpha`
  rectangle, checks the returned range is empty then expands to a character
  belonging to `alpha`:
  `PASS: external IUIAutomation TextPattern RangeFromPoint hit test`.
  `ITextProvider::GetVisibleRanges` computes the actual visible RichEdit
  viewport from `EM_GETFIRSTVISIBLELINE`/`EM_GETLINECOUNT` and per-line
  `EM_LINEINDEX`/`EM_POSFROMCHAR` versus client height, converting RichEdit
  internal collapsed-CRLF offsets to expanded UIA offsets; probe sets 40 lines
  and checks the visible range contains `line 0`, excludes `line 39` and is
  shorter than the full text:
  `PASS: external IUIAutomation TextPattern visible ranges viewport`.
  `ITextRangeProvider::ScrollIntoView(TRUE)` converts the range start to
  RichEdit internal coordinates and uses `EM_EXLINEFROMCHAR` +
  `EM_LINESCROLL` to align the target line to the top; the probe scrolls to
  `line 30` and verifies the visible viewport starts with `line 30` without
  `line 0`:
  `PASS: external IUIAutomation TextPattern ScrollIntoView align_to_top`.
  `ITextProvider::RangeFromChild` validates the child provider
  (`SeedUIAEdit`/self accepted, foreign element rejected with `E_INVALIDARG`)
  and returns the full document range for the edit; probe verifies both
  accepted and rejected elements:
  `PASS: external IUIAutomation TextPattern RangeFromChild validation`.
  RichEdit widgets enable native TSF (`SES_USECTF` + `EM_SETCTFOPENSTATUS`)
  and observe the focused `ITfContext` through an `ITfTextEditSink`; each
  write session enumerates `ITfContextComposition`/`ITfCompositionView` ranges
  and `ITfRangeACP::GetExtent` to update the provider without mutating the
  document. Text edits implement `ITextEditProvider` (`ITextEditPattern`,
  `UIA_IsTextEditPatternAvailablePropertyId`): `GetActiveComposition`/
  `GetConversionTarget` return tracked ranges during composition (NULL when
  inactive), and the provider raises `UIA_TextEdit_TextChangedEventId` for
  `Composition`/`CompositionFinalized` plus
  `UIA_TextEdit_ConversionTargetChangedEventId`. The external
  `CUIAutomation8`/`IUIAutomation3` probe registers TextEdit event handlers,
  drives native TSF composition `ka` through
  `ITfInsertAtSelection`/`StartComposition`/`ITfRange::SetText`, finalizes to
  `か` with `EndComposition`, and checks finalized document/event and inactive
  NULL ranges:
  `PASS: external IUIAutomation TextEditPattern composition and events`,
  `PASS: external IUIAutomation TextEditPattern native TSF composition and events`.
  A native TSF candidate fixture registers an `ITfUIElement`/
  `ITfCandidateListUIElement` with `ITfUIElementMgr`, shows a popup candidate
  window positioned from the RichEdit caret, validates all candidate-list
  methods/pages/selection/flags/document manager through `GetUIElement`,
  observes `ITfUIElementSink` Begin/Update/End callbacks, updates selection
  with `UpdateUIElement`, commits the selected candidate through the TSF
  composition and unregisters/hides on end:
  `PASS: external IUIAutomation TextEditPattern native TSF candidate window`,
  `PASS: native Windows TSF candidate window and ITfCandidateListUIElement`.
  Static label widgets now expose UIA Text providers (`SeedUIALabel`,
  `Label`/`label`, no InvokePattern, non-focusable) and
  `gui_widget_set_labeled_by`/`gui_core_widget_set_labeled_by` syncs
  `UIA_LabeledByPropertyId` on Windows so the client resolves the label
  element. Evidence:
  `PASS: external IUIAutomation LabeledBy and label provider attributes`.
  Form-state properties are mutable too: `gui_core_widget_set_form_state`/
  `gui_widget_set_form_state` sync `UIA_IsRequiredForFormPropertyId` and
  `UIA_IsDataValidForFormPropertyId` through
  `win32_widget_set_form_state`, raising On/Off property-changed events; the
  external probe verifies events and bool values:
  `PASS: external IUIAutomation IsRequiredForForm/IsDataValidForForm property changed events`.
  Status widgets now expose a live StatusBar provider
  (`SeedUIAStatus`, `LiveSetting=Polite`, non-focusable/no Invoke) and raise
  `UIA_LiveRegionChangedEventId` on text changes; the external probe verifies
  attributes and sender-named event delivery:
  `PASS: external IUIAutomation live status provider and LiveRegionChanged event`.
  Tooltip text also backs `UIA_FullDescriptionPropertyId`, with
  HelpText+FullDescription property-changed delivery on tooltip changes:
  `PASS: external IUIAutomation FullDescription property and property changed event`.
  `gui_widget_set_described_by`/`gui_core_widget_set_described_by` and
  `win32_widget_set_described_by` link the `Notes help` label; Windows returns
  `VT_ARRAY|VT_UNKNOWN` provider array for `UIA_DescribedByPropertyId`
  (`IUIAutomationElementArray` on the client), verified by the external probe:
  `PASS: external IUIAutomation DescribedBy and description provider attributes`.
  UIA `Toggle` now posts `WM_SPROUT_TOGGLE_SYNC`; the backend reconciles native
  `win32_widget_get_checked` into `gui_core`, so the external probe's final
  Off toggle is observed by `gui_widget_is_checked` before the gate click:
  `PASS: gui_core checked state synced from UIA Toggle events`.
  Modern metadata properties are exposed too: `ProviderDescription` includes
  `Seed Win32 UIA provider`, `IsPeripheral` is true for status widgets and false
  for normal widgets/items, and `OptimizeForVisualContent` is false:
  `PASS: external IUIAutomation ProviderDescription/IsPeripheral/visual metadata`.
  `gui_widget_set_flows_to`/`win32_widget_set_flows_to` links `Notes field` ->
  `Notes`; Windows exposes `FlowsTo` (label array) and derived `FlowsFrom`
  (notes array) as client `IUIAutomationElementArray`:
  `PASS: external IUIAutomation FlowsTo/FlowsFrom element arrays`.
  `gui_widget_set_controller_for(option, status)` /
  `win32_widget_set_controller_for` exposes `UIA_ControllerForPropertyId` as a
  one-element provider array; the probe resolves `Option` to
  `Ready status`/`SeedUIAStatus`:
  `PASS: external IUIAutomation ControllerFor element array`.
  ARIA metadata is exposed via `AriaRole` (textbox/button/listbox/tablist/
  status/separator/option/tab; empty label) and `AriaProperties`
  (`checked/disabled/live/multiselectable/readonly/selected` pairs), verified by
  the external probe:
  `PASS: external IUIAutomation AriaRole/AriaProperties attributes`.
  Additional TextPattern attributes now report text flow direction (0 unless
  `WS_EX_LAYOUTRTL`), horizontal alignment (Left/Center/Right from edit style),
  CapStyle_None, empty StyleName and StyleId 0, verified on the document range:
  `PASS: external IUIAutomation text flow/alignment/cap/style attributes`.
  RichEdit widgets use native TSF composition (the `WM_IME_*` fallback is
  kept only for non-RichEdit text controls); the test driver creates a real
  TSF composition (`StartComposition`/`SetText`/`EndComposition`) and the
  `windows-ime` gate verifies native document transitions `>` -> `>あ` ->
  `>あx` -> `>あxかな` -> `>あx`, plus a candidate fixture composing `ka`,
  selecting candidate 2 (`蚊`) and committing it natively to `>蚊`:
  `PASS: native Windows TSF RichEdit composition pre-edit/commit/cancel`,
  `PASS: native Windows TSF candidate window and ITfCandidateListUIElement`.
  Limit: production installed TSF IME engines remain outside the fixture; the
  fixture exercises the native TSF candidate-window contract. The arm64
  `macmini` (macOS 26.6.2)
  `portable_gate` font-width flake (`font family/weight/italic/decoration
  pixels mismatch`) is fixed by caching `sgp_font_for_run` results and
  falling back to Menlo/fixed-pitch if `monospacedSystemFontOfSize:` returns
  nil; `gui_gates_arm64 gui` passed 15/15 runs (`macos-sprout-gui: ok`). Linux
  x86-64 regressions were re-run locally on the X11 stack: `linux-sprout-gui:
  ok`, `linux-sprout-accessibility: ok` (AT-SPI actions, list select-all,
  checkable/checked toggle state sync, relation sets, layout attributes and
  text runs), `linux-sprout-ime: ok` (IBus test engine)
  and `linux-sprout-orca: ok` (real Orca speech controls). Headless Wayland
  also re-ran (`linux-sprout-wayland: ok`), and both macOS hosts passed `gui`,
  `accessibility` and `ime` (`macos-sprout-*: ok`), including `macbook`
  x86-64 macOS 14.8.9 after the stable `AXFontBold`/`AXFontItalic` key fix.
  Remaining blockers: external AXObserver/VoiceOver is blocked by TCC
  (`SKIP: external AXObserver probe requires macOS Accessibility permission`),
  production Wayland compositor packaging/evidence remains open, real installed
  TSF IME engines remain outside the fixture, and `macbook` x86-64 became
  unreachable again at the final sync of this slice (`No route to host`) after
  passing its gates earlier in the slice.
  Each batch pushes
  8-level undo/redo snapshots (text <=65,535 UTF-16 units plus full
  selection ranges); `WM_UNDO`/`EM_UNDO` moves current state to redo and
  `EM_REDO` moves it back to undo, restoring text, provider styles and
  selections and emitting `ValueChanged`/`TextChanged`; new edits clear redo,
  and selection/native-input/`WM_SETTEXT`/destroy clear both stacks; internal
  edits are non-undoable so RichEdit's native undo queue is not polluted.
  Portable
  `text` drawing on Linux X11/Wayland and macOS renders full per-run styles:
  `gui_platform_text_run_width`/`gui_platform_window_text_run` drive Pango
  (Linux) and AppKit `NSFont`/`NSAttributedString` (macOS) with family, size,
  weight (bold >=600), italic/oblique, underline/strikethrough and colors;
  super/subscript scales glyphs to `max(8, 2/3 * size)` and shifts the baseline
  by -size/2 / +size/2 px across UTF-8 code-point ranges and CRLF lines;
  logical line heights are `max(16, effective style size)` and row fitting,
  scrolling and drawing use cumulative heights (size-24 line = 24 px; <=16 px
  keeps 16 px pitch); background rectangles use the same dynamic height
  (`max(line_height, layout_size + 2)`), so a 24 px line paints a 24 px
  background; style updates redraw/resync the widget. Evidence:
  `portable_gate.sd` scans exact full-block fg/bg/vertical pixels, a styled
  second line, size 8 vs 16, normal vs bold, italic slant, monospace vs sans
  family and underline/strikethrough rows, printing
  `PASS: per-run foreground/background/vertical text pixels` and
  `PASS: per-run family/size/weight/italic/underline/strike pixels` on
  `linux-sprout-gui: ok`, `linux-sprout-wayland: ok` and
  `macos-sprout-gui: ok`. `GuiTextStyle.style`
  accepts canonical combinations of optional italic/oblique, optional
  `underline`, optional `strikethrough` and optional superscript/subscript;
  underline/strikethrough tokens map to `TextDecorationLineStyle_Single` (1),
  plain to None (0), superscript/subscript tokens set per-run boolean vertical
  attributes, and `GuiTextStyle.color` (`-1` or `0xRRGGBB`) maps to per-run
  `ForegroundColor` COLORREF. `uia_probe.sd` runs `win32_uia_client_style_probe`
  through a real out-of-process `IUIAutomation` client before SetValue and
  checks the styled `ready` range (`DejaVu Sans Mono`, size 14, weight 700,
  italic, underline 1, strikethrough 1, subscript true, ForegroundColor red
  `0xFF`, BackgroundColor blue `0xFF0000`) against plain `か` (weight 400,
  non-italic, underline 0, strikethrough 0, superscript/subscript false,
  system colors):
  `PASS: external IUIAutomation TextPattern per-run font attributes`,
  `PASS: external IUIAutomation TextPattern per-run underline attribute`,
  `PASS: external IUIAutomation TextPattern per-run strikethrough attribute`,
  `PASS: external IUIAutomation TextPattern per-run subscript attribute`,
  `PASS: external IUIAutomation TextPattern per-run foreground color`,
  `PASS: external IUIAutomation TextPattern per-run background color`,
  `windows-sprout-accessibility: ok` on the interactive Windows desktop.
  `GetAttributeValue` now implements mixed-range semantics: it scans the
  whole range's effective runs/default and returns
  `UiaGetReservedMixedAttributeValue` (`VT_UNKNOWN`) when a supported
  attribute varies, `UiaGetReservedNotSupportedValue` for unsupported IDs,
  and uniform native values otherwise (`IsHidden` is uniform false; `Culture`
  returns the Win32 user locale string).
  `FindAttribute` searches forward/backward and returns the contiguous
  matching subrange. The out-of-process UIA probe checks all nine mixed
  font+decoration+vertical+color attributes against the client reserved value,
  uniform read-only/hidden/superscript, `Culture` matching
  `GetUserDefaultLocaleName`,
  reserved-not-supported for unsupported `AnnotationTypes`, and
  `FindAttribute` for weight 700 (`ready`), 400 backward (`éか`), underline 1
  forward (`ready`), underline 0 backward (`éか`), strikethrough 1 forward
  (`ready`) and strikethrough 0 backward (`éか`):
  `PASS: external IUIAutomation uniform Culture and decoration text attributes`,
  `PASS: external IUIAutomation mixed-range attributes and FindAttribute`,
  `windows-sprout-accessibility: ok`.
  `ITextRangeProvider::Move`, `MoveEndpointByUnit` and
  `ExpandToEnclosingUnit` now implement `Character`, `Format`, `Word`, `Line`,
  `Paragraph`, `Page` and `Document` boundaries over the live UTF-16 control
  text (line/page terminators included, word trailing breaks, paragraph blank
  lines, style-run `Format` boundaries). Real provider-side multi-selection now
  reports `SupportedTextSelection_Multiple` with up to 4 sorted non-overlapping
  selections: `GetSelection` returns the full array, `Select` resets to one
  range, `AddToSelection` inserts disjoint ranges (rejecting overlap with
  `E_INVALIDARG` and moving the caret for a degenerate range), and
  `RemoveFromSelection` removes matching ranges/collapses the last to a
  degenerate caret while raising `TextSelectionChanged`; native mouse/key/edit
  messages and `WM_SETTEXT` reset the collection to the native control's live
  single selection. The external probe sets a multi-line/page fixture via
  ValuePattern, verifies Character/Word/Line/Paragraph/Page `Move` and endpoint
  movement plus Format runs, then `Select("alpha")`, adds `beta`/`third` to 3
  ranges, rejects overlapping `lph` add, removes down to `alpha` and collapses
  the last range, restoring `uia-external`:
  `PASS: external IUIAutomation range units and multi-selection semantics`,
  `windows-sprout-accessibility: ok`.
  List and tab widgets expose `SelectionPattern` (`ISelectionProvider`)
  and dynamic child `SelectionItemPattern` (`ISelectionItemProvider`)
  providers: LISTBOX uses `LBS_EXTENDEDSEL` with
  `LB_GETSELCOUNT`/`LB_GETSELITEMS`/`LB_SETSEL`/`LB_GETSEL` (extended
  multi-selection, `CanSelectMultiple=true`, `IsSelectionRequired=false`),
  plus `win32_list_select_all`/`backend_list_select_all` selecting every item;
  `Select` resets to one item, `AddToSelection` adds an unselected item,
  `RemoveFromSelection` removes it, and `GetSelection` arrays include all
  selected items. SysTabControl32 uses `TCM_GETCURSEL`/`TCM_SETCURSEL`
  (single, required); containers also return matching
  `UIA_SelectionCanSelectMultiplePropertyId` (true list/false tabs) and
  `UIA_SelectionIsSelectionRequiredPropertyId` (false list/true tabs) from
  `GetPropertyValue`, verified by the external selection probe; main providers
  also serve `GetPropertyValue` bounding rectangles (`VT_ARRAY|VT_R8` screen
  rects), `ProcessId`, `FrameworkId=Seed`, localized control types
  (`button`/`edit`/`list`/`tab`/`splitter`), and false dialog/required-for-form
  flags, with the probe checking list/Password rectangles and attributes;
  item providers expose Name/ControlType/IsEnabled/IsSelected/
  SelectionContainer and Select/AddToSelection/RemoveFromSelection raising
  `ElementSelected`/`ElementRemovedFromSelection` and
  `Selection_Invalidated`; switching selection now raises
  `ElementRemovedFromSelection` for the previously selected item as well, and
  `AddToSelection` raises `ElementAddedToSelection` for a newly selected item.
  The external selection probe finds sibling list/tab controls, verifies list
  `alpha->none->alpha->beta->alpha->beta` via retained item providers and
  SelectionItemPattern, tab Tab One/Tab Two selection, registers
  `IUIAutomationEventHandler` handlers for `ElementSelected`/
  `ElementRemovedFromSelection` (`TreeScope_Subtree`) and
  `Selection_Invalidated` (container), verifies sender names for list
  `alpha->beta->alpha` and tab `Tab One->Tab Two->Tab One`, tests
  `AddToSelection` `ElementAddedToSelection` delivery, and registers an
  automation event handler for `UIA_Invoke_InvokedEventId` on the `Open`
  button while invoking it (the gate drains that click alongside the splitter
  sync). Evidence:
  `PASS: external IUIAutomation SelectionPattern/SelectionItemPattern on list and tabs`,
  `PASS: external IUIAutomation ItemContainerPattern FindItemByProperty`
  (list/tab containers implement `IItemContainerProvider`; `FindItemByProperty`
  supports next-item `propertyId=0` and property matching; the probe resolves
  `beta.md` at position 2, advances to `gamma.rs`, finds the selected item and
  verifies missing names return no element),
  `PASS: external IUIAutomation LegacyIAccessiblePattern properties and default action`
  (all main/item providers implement `ILegacyIAccessibleProvider` with MSAA
  roles/states/names/values, `SetValue`, default actions and
  `DoDefaultAction`; the probe validates button/edit/list-item properties,
  edit `SetValue` restore and `gamma.rs` default-action selection),
  `PASS: external IUIAutomation LegacyIAccessiblePattern GetCurrentSelection array`
  (the legacy selection path returns `IUIAutomationElementArray` with one
  `gamma.rs`, an empty array for a leaf item, two selected items
  `alpha.txt`+`gamma.rs` after `SELFLAG_ADDSELECTION`, and one item after
  restoring default action),
  `PASS: external IUIAutomation WindowPattern state transitions`
  (the top-level window provider implements `IWindowProvider` with
  `UIA_WindowControlTypeId`/`WindowPattern`; the probe verifies
  `CanMaximize`/`CanMinimize`/`IsModal=false`/`IsTopmost=false`, initial
  `Normal`/`ReadyForUserInteraction`, `WaitForInputIdle`, native
  `Maximized`/`Minimized`/`Normal` transitions plus restored properties, and
  property-changed events for `WindowVisualState`/`WindowInteractionState`
  yielding
  `PASS: external IUIAutomation WindowPattern property changed events` and
  external `ShowWindow` transitions yielding
  `PASS: external IUIAutomation WindowPattern external ShowWindow events`),
  `PASS: external IUIAutomation selection events for list and tabs`,
  `PASS: external IUIAutomation ElementAddedToSelection events for list and tabs`,
  `PASS: external IUIAutomation SelectionItem IsSelected property changed events`,
  `PASS: external IUIAutomation InvokePattern on list/tab items`,
  `PASS: external IUIAutomation Invoke event on button`,
  `PASS: external IUIAutomation StructureChanged events for list and tabs`
  (wrapper add/remove/clear raise ChildAdded on the new item provider,
  ChildRemoved on the container with the removed item runtime ID, and
  ChildrenInvalidated on clear; `win32_list_remove` now covers LISTBOX
  `LB_DELETESTRING` and SysTabControl32 `TCM_DELETEITEM`; the external probe
  registers `IUIAutomationStructureChangedEventHandler` on list/tab and
  matches added `SeedUIAListItem`/`SeedUIATabItem` and removed
  `SeedUIAList`/`SeedUIATabs` senders),
  `PASS: native Windows ListBox SelectAll multi-selection` (gate calls
  `gui_list_select_all` and requires primary index 0, then the external probe
  sees 24 selected items before selection/add/remove/restore checks);
  `windows-sprout-accessibility: ok`, and `windows-sprout-gui: ok` remains
  green after updating smoke/context list selection to `LB_SETSEL`.
  Selection switches also raise `UIA_SelectionItemIsSelectedPropertyId`
  property-changed events (`true->false` on the old item and `false->true` on
  the new item); the external probe subscribes on the list with
  `TreeScope_Subtree`, selects `beta.md`, observes both transitions and
  restores `alpha.txt`.
  List/tab item providers implement `IInvokeProvider` (`InvokePattern`,
  `IsInvokePatternAvailable=true`): `Invoke` selects the item through the
  SelectionItem path (raising selection events) and raises
  `UIA_Invoke_InvokedEventId`; the external probe invokes `gamma.rs` and
  `Tab Two`, matches sender names, verifies selected state, and restores
  `alpha.txt`/`Tab One`.
  The list/tab providers now expose a real fragment child tree:
  containers implement `IRawElementProviderFragment`/`FragmentRoot` and items
  implement `IRawElementProviderFragment` with
  `Navigate(FirstChild/LastChild/Parent/NextSibling/PreviousSibling)`,
  `GetRuntimeId` (`UiaAppendRuntimeId` + container/index id),
  `get_BoundingRectangle` (`LB_GETITEMRECT`/`TCM_GETITEMRECT` mapped to screen),
  `get_FragmentRoot`, `SetFocus`, and root `GetFocus`/
  `ElementProviderFromPoint`. The external probe now discovers unselected list
  and tab items through `FindAll(TreeScope_Children, CreateTrueCondition)`,
  checks their ControlType/Name/bounds/runtime id, and drives SelectionItem
  patterns from the discovered children without native selection setup:
  `windows-sprout-accessibility: ok`.
  LISTBOX now exposes `IScrollProvider` (`ScrollPattern`) with
  `LB_GETCOUNT`/`LB_GETITEMHEIGHT`/`LB_GETTOPINDEX`/`LB_SETTOPINDEX`
  vertical metrics and real horizontal scrollbar metrics from
  `GetScrollInfo(SB_HORZ)` over `WS_HSCROLL`/`LB_SETHORIZONTALEXTENT` (widest
  item text measured with `GetTextExtentPoint32W` + scaled padding).
  Horizontal `HorizontallyScrollable`, `HorizontalViewSize`,
  `HorizontalScrollPercent` and `Scroll`/`SetScrollPercent` move the scrollbar
  via `WM_HSCROLL SB_THUMBPOSITION` (`SetScrollInfo` fallback above 16-bit
  position). The Windows fixture adds 24 list items with item 23 long enough
  to overflow; the external probe verifies raw TreeWalker First/LastChild,
  Parent (List/Tab control type), Next/PrevSibling, ScrollPattern
  `VerticallyScrollable=1`/`HorizontallyScrollable=1`, vertical and horizontal
  view sizes in (0,100), vertical + horizontal `SetScrollPercent(50)` ->
  `LargeIncrement` increase -> reset 0, and resized list fragment bounds
  (`MoveWindow +60/+40` then container/item rectangles remain valid):
  `PASS: external IUIAutomation fragment navigation, resized bounds and ScrollPattern`,
  `PASS: external IUIAutomation horizontal ScrollPattern on LISTBOX`,
  `PASS: external IUIAutomation BoundingRectangle property changed event`
  (provider tracks last window rect and raises
  `UIA_AutomationPropertyChangedEventId`/`UIA_BoundingRectanglePropertyId`
  with old/new `VT_ARRAY|VT_R8` rect from `WM_WINDOWPOSCHANGED`; the external
  probe registers the handler on the list, resizes it with `MoveWindow
  +60/+40`, waits for the event and checks new bounds),
  `PASS: external IUIAutomation Orientation/ItemType/ItemStatus/IsDataValidForForm attributes`
  (providers expose Orientation Vertical list/Horizontal tabs/splitter axis,
  ItemType List/Tabs/Edit/Button/Splitter and ListItem/TabItem, ItemStatus
  empty on containers and selected/unselected on items, and false
  IsDataValidForForm; probe checks list/tabs and selected/unselected
  alpha/beta),
  `windows-sprout-accessibility: ok`; `windows-sprout-gui: ok` remains green.
  External point-hit is now verified too: the probe makes the gate window
  topmost (`SetWindowPos(HWND_TOPMOST)`), calls
  `IUIAutomation::ElementFromPoint` at the center of the resized list's
  `beta.md` item and of `Tab Two`, asserts the returned `ListItem`/`TabItem`
  fragment/name, then restores `HWND_NOTOPMOST`:
  `PASS: external IUIAutomation ElementFromPoint fragment point-hit`,
  `windows-sprout-accessibility: ok`.
  List/tab item providers also implement `IScrollItemProvider`
  (`ScrollItemPattern`): LISTBOX `ScrollIntoView` computes the visible row
  window and adjusts `LB_SETTOPINDEX` to expose the target item; tabs return
  `S_OK`. The probe obtains `item-23` via `FindAll`, resets scroll to 0, calls
  `ScrollIntoView`, checks vertical percent >0 and the item bounds inside the
  list container, resets scroll, and calls tab `ScrollIntoView`:
  `PASS: external IUIAutomation ScrollItemPattern ScrollIntoView`,
  `windows-sprout-accessibility: ok`.
  Tab controls now also expose horizontal `IScrollProvider` (`ScrollPattern`)
  over native SysTabControl32 tab scrolling: metrics cache item spacing,
  visible columns and maximum scroll units from native item rects by
  temporarily enabling `TCS_BUTTONS` and moving `TCM_SETCURFOCUS` under
  `WM_SETREDRAW`, then restore the style so selection is unchanged. The
  fixture adds an 8-tab `scroll_tabs` control; the external probe verifies
  horizontal scrollability, view size in (0,100), `SetScrollPercent(50)` ->
  `LargeIncrement` increase -> reset 0, and `Scroll One` selection preserved:
  `PASS: external IUIAutomation tab ScrollPattern preserves selection`,
  `windows-sprout-accessibility: ok`; existing `windows-sprout-gui: ok`
  remains green.
  Checkable button providers now implement `IToggleProvider`
  (`TogglePattern`, `UIA_TogglePatternId=10015`): non-checkable buttons remain
  Invoke-only while `gui_widget_set_checkable(true)` buttons report
  `UIA_IsTogglePatternAvailablePropertyId=true`, expose
  `UIA_ToggleToggleStatePropertyId` as VT_I4 Off(0)/On(1), initialize state
  from `gui_widget_set_checked`, and raise a toggle-state property-changed
  event on `Toggle`. The Windows fixture creates an `Option` checkable button
  (initially checked) and the external probe verifies availability, initial
  On, property On, and Toggle -> Off -> On. The gate then presses `Option`
  through the accessibility invoke path and verifies the backend flips
  `gui_widget_is_checked` to false and resyncs the native provider:
  `PASS: external IUIAutomation TogglePattern state`,
  `PASS: checkable button click syncs checked state`,
  `windows-sprout-accessibility: ok`.
  Item providers also expose `PositionInSet` (1-based index), `SizeOfSet`
  (list/tab count) and real `IsOffscreen` (item rect intersected with visible
  container client rect and root visibility/minimized state); item
  `HasKeyboardFocus` reports the selected item when its container has focus.
  The main provider's `IsOffscreen` checks window/root visibility, minimized
  state and parent-client intersection, and `HelpText` returns the native
  tooltip text. The external probe verifies list `alpha`/`beta`/`item-23`
  positions 1/2/24 and size 24, `item-23` offscreen before `ScrollIntoView`
  and onscreen after, tab items positions 1/2 size 2 and onscreen, and the
  `Notes` edit `HelpText=Scratch notes`/`IsOffscreen=false`:
  `PASS: external IUIAutomation PositionInSet/SizeOfSet and IsOffscreen on list/tab items`,
  `PASS: external IUIAutomation HelpText and IsOffscreen on edit`,
  `windows-sprout-accessibility: ok`; `windows-sprout-gui: ok` remains green.
  External UIA event delivery is now exercised too: the probe registers a
  property-changed handler for `UIA_ToggleToggleStatePropertyId` and verifies
  `Toggle` delivers Off then On events, registers a global focus-changed
  handler, calls item `SetFocus` on `beta.md`, and waits for
  `UIA_AutomationFocusChangedEventId` matching the sender name. Fragment
  `SetFocus` raises that event for list/tab item providers and main providers:
  `PASS: external IUIAutomation Toggle property changed events (Off/On)`,
  `PASS: external IUIAutomation AutomationFocusChanged event on list item SetFocus`,
  `windows-sprout-accessibility: ok`; `windows-sprout-gui: ok` remains green.
  Custom UIA providers also raise `UIA_AutomationPropertyChangedEventId` for
  `UIA_IsEnabledPropertyId` from native `WM_ENABLE` transitions; the external
  probe registers an `IsEnabled` property handler, calls `EnableWindow` off/on
  on the toggle button, verifies the `IsEnabled` property value and waits for
  Off/On events:
  `PASS: external IUIAutomation IsEnabled property changed events (Off/On)`,
  `windows-sprout-accessibility: ok`; `windows-sprout-gui: ok` remains green.
  Non-text providers cache their caption at attach and update it on
  `WM_SETTEXT`, raising `UIA_NamePropertyId` property-changed only when the
  text actually changed. The external probe renames the `Option` button via
  `WM_SETTEXT`, checks the `Name` property and restores it:
  `PASS: external IUIAutomation Name property changed event`,
  `windows-sprout-accessibility: ok`; `windows-sprout-gui: ok` remains green.
  `ScrollItemPattern.ScrollIntoView` computes the item's `IsOffscreen` state
  before/after scrolling and raises `UIA_IsOffscreenPropertyId`
  property-changed on the item provider when it changes; the probe subscribes
  on `item_last` before `ScrollIntoView` and observes the Offscreen->Onscreen
  event:
  `PASS: external IUIAutomation IsOffscreen property changed event on ScrollIntoView`,
  container providers handle `WM_SHOWWINDOW` (predicting visibility from
  `wParam` because the message precedes the style change) and raise
  `UIA_IsOffscreenPropertyId` property-changed on show/hide; probe subscribes
  on the hidden button, calls `ShowWindow(SW_SHOW)` then `SW_HIDE`:
  `PASS: external IUIAutomation IsOffscreen property changed event on ShowWindow`.
  Providers cache `last_has_focus` from `WM_SETFOCUS`/`WM_KILLFOCUS`, serve
  `HasKeyboardFocus` from the cache and raise property-changed On/Off; the
  probe focuses the password edit through UIA then `Option`, verifying
  On/true then Off/false plus Option true:
  `PASS: external IUIAutomation HasKeyboardFocus property changed events (On/Off)`,
  providers cache `last_readonly`, handle `EM_SETREADONLY` and raise
  `UIA_ValueIsReadOnlyPropertyId` property-changed On/Off; the probe toggles
  the Notes edit via `EM_SETREADONLY` TRUE/FALSE:
  `PASS: external IUIAutomation ValueIsReadOnly property changed events (On/Off)`,
  `windows-sprout-accessibility: ok`; `windows-sprout-gui: ok` remains green.
  `win32_widget_set_tooltip` now raises `UIA_HelpTextPropertyId`
  property-changed when the tooltip text changes; the external probe
  subscribes on the `Notes` edit, signals readiness through a temp handshake
  file consumed by the parent probe loop (which applies `uia-help-event` and
  restores `Scratch notes`), and waits for the event:
  `PASS: external IUIAutomation HelpText property changed event`,
  `windows-sprout-accessibility: ok`; `windows-sprout-gui: ok` remains green.
  Password/hidden semantics are exercised too: the main provider returns
  `UIA_IsPasswordPropertyId=true` only for text providers with the
  `ES_PASSWORD` style; the external probe locates the password `Edit` and
  hidden `Hidden` button and verifies password
  `IsPassword=true`/`IsOffscreen=false`, hidden button
  `IsOffscreen=true`/`IsPassword=false`:
  `PASS: external IUIAutomation IsPassword and hidden IsOffscreen attributes`,
  `windows-sprout-accessibility: ok`; `windows-sprout-gui: ok` remains green.
  Splitters now expose `IExpandCollapseProvider` over their real collapsed
  state via a hidden child anchor HWND (`STATIC` `SeedUIAExpander`, Group
  control type, `SeedUIASplitter` automation id, no Invoke/Toggle).
  `get_ExpandCollapseState` maps native `SeedSplitter.collapsed` to
  `Expanded`/`Collapsed`; `Expand`/`Collapse` update the collapsed flag,
  responsive-splitter flags and relayout the main window, raising
  `UIA_ExpandCollapseExpandCollapseStatePropertyId` property-changed when
  changed. The Windows fixture creates a splitter and the external probe
  verifies availability, initial Expanded, Collapse -> Collapsed, state
  property updates, Expand -> Expanded and a final Collapse -> Collapsed:
  `PASS: external IUIAutomation ExpandCollapsePattern on splitter`,
  `windows-sprout-accessibility: ok`; `windows-sprout-gui: ok` remains green.
  The probe also registers a property-changed handler for
  `UIA_ExpandCollapseExpandCollapseStatePropertyId` and verifies `Collapse`
  delivers Collapsed and `Expand` delivers Expanded events:
  `PASS: external IUIAutomation ExpandCollapse property changed events (Collapsed/Expanded)`,
  `windows-sprout-accessibility: ok`; `windows-sprout-gui: ok` remains green.
  `Expand`/`Collapse` now post `WM_SPROUT_SPLITTER_SYNC` to the window; the
  Windows backend drains it as `GUI_EVENT_POLL`, reads the native splitter via
  `win32_splitter_get_collapsed` and reconciles `gui_core` in
  `backend_window_next_event` and `backend_splitter_is_collapsed`
  (`gui_splitter_is_collapsed` is public). The gate verifies the final
  Collapsed state through `gui_splitter_is_collapsed`, restores expanded via
  `gui_splitter_set_collapsed`, and requires the sync marker:
  `PASS: gui_core splitter state synced from UIA ExpandCollapse events`,
  `windows-sprout-accessibility: ok`; `windows-sprout-gui: ok` remains green.
  The external probe now treats non-zero probe statuses as failures (including
  Win32 C `int` negative returns encoded above 2^31), filters native ListBox
  scrollbar children from ListItem fragment assertions, uses fixed
  endpoint/style probe expectations, and restores the resized list in
  parent-client coordinates so the gate enforces every probe check reliably.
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
  Per-run styles sync through `sgp_window_accessible_styles` into SGView and
  are exposed by `accessibilityAttributedStringForRange:`
  (`NSAccessibilityFontTextAttribute` name/family/size, macOS 26 bold/italic
  attributes, `NSAccessibilityUnderlineTextAttribute`,
  `NSAccessibilityStrikethroughTextAttribute`,
  `NSAccessibilitySuperscriptTextAttribute` with `1`/`-1`/`0`,
  `NSAccessibilityForegroundColorTextAttribute` and
  `NSAccessibilityBackgroundColorTextAttribute` NSColor for colored runs) and
  `accessibilityStyleRangeForIndex:` for styled/default UTF-16 boundaries;
  RTF attributed output also carries
  `NSUnderlineStyleAttributeName`/`NSStrikethroughStyleAttributeName` plus
  `NSForegroundColorAttributeName`/`NSBackgroundColorAttributeName`; value replacement
  clears stale runs. The gate snapshot invokes those methods and verifies
  styled [0,5) `ready` (`DejaVu Sans Mono`, size 14, bold=1, italic=1,
  underline=1, strike=1, position=1, color=ff0000, bg=0000ff) against plain
  [5,7) (size 12, bold=0, italic=0, underline=0, strike=0, position=0,
  color=000000, bg=ffffff):
  `PASS: native NSAccessibility per-run text attributes`,
  `PASS: native NSAccessibility per-run decoration attributes`,
  `PASS: native NSAccessibility per-run vertical position attribute`,
  `PASS: native NSAccessibility per-run foreground color`,
  `PASS: native NSAccessibility per-run background color`,
  `macos-sprout-accessibility: ok` on `macos-arm64`.
  SGView overrides `setFrame:` and posts `NSAccessibilityMovedNotification`
  on origin changes and `NSAccessibilityResizedNotification` on size changes;
  the accessibility gate resizes and moves the `Multiline` widget and requires
  both notification counts to increase:
  `PASS: native NSAccessibility moved/resized notifications posted`,
  `macos-sprout-accessibility: ok` on `macos-arm64`.
  SGView also implements the selection/read side:
  `accessibilityNumberOfCharacters`, `accessibilitySelectedTextRange`/
  `setAccessibilitySelectedTextRange:`, `accessibilitySelectedText`,
  `accessibilitySelectedTextRanges`/`setAccessibilitySelectedTextRanges:`,
  `accessibilityStringForRange:` and `accessibilityRangeForIndex:`
  (composed-character ranges). Multi-selection ranges accept 1..4 NSValue
  entries, clamp/sort by location and reject overlapping ranges without state
  change; singular `accessibilitySelectedTextRange` mirrors the first range.
  `sgp_window_accessible_text` converts the portable UTF-8 code-point caret to
  a UTF-16 degenerate selection and value replacement clears it; selection
  changes post `NSAccessibilitySelectedTextChangedNotification`. The snapshot
  drives a temporary [0,5) selection probe plus multi-range setter
  (`[0,2)`, `[4,7)`) and overlapping-range rejection checks, then restores the
  caret:
  `axread label=Notes count=7 selection=7,0 selected= probe_selection=0,5
  probe_text=ready string=ready index_at=5 index_range=5,1 multi_ranges_ok=1
  multi_overlap_rejected=1`, `PASS: native NSAccessibility selection/read
  interfaces`, `PASS: native NSAccessibility multi-selection ranges`,
  `macos-sprout-accessibility: ok` on `macos-arm64`.
  SGView now also implements `accessibilityVisibleCharacterRange` (union of
  drawn visible line ranges from `_sgLines` origins and view height),
  `accessibilityLineForIndex:` (0-based CR/LF/CRLF lines),
  `accessibilityRangeForLine:` (UTF-16 line range including terminator),
  `accessibilityBoundsForRange:` (visible per-line local rects using actual
  styled attributed-run widths and dynamic per-line heights over drawn line
  origins; scrolled-out lines return zero) and
  `accessibilityFrameForRange:` (`NSAccessibilityFrameInView` conversion to
  screen coordinates, or zero for offscreen rects). The snapshot validates
  line/range methods and local/screen rectangle dimensions:
  `axrange label=Notes visible=0,7 line_at=5 line=0 line_range=0,7 frame_ok=1`
  with bounds/frame values, `PASS: native NSAccessibility line/range bounds
  interfaces`, `macos-sprout-accessibility: ok` on `macos-arm64`.
  The remaining parameterized interfaces now include `accessibilityRTFForRange:`
  (RTF data via `NSAttributedString`/`NSRTFTextDocumentType`),
  `accessibilityRangeForPosition:` (screen point -> composed-character range
  using the same local text metrics) and `accessibilityInsertionPointLineNumber`
  (0-based line of the selection/caret); the snapshot verifies the RTF header,
  character-1 center hit (`position_range=1,1`) and insertion line 0:
  `PASS: native NSAccessibility RTF/position/insertion interfaces`,
  `macos-sprout-accessibility: ok` on `macos-arm64`.
  Multi-line rendering now splits GUI_TEXT on CR/LF/CRLF, draws every logical
  line (including empty lines) at its own origin, and supports vertical
  row-window scrolling: `gui_widget_goto_line` scrolls to keep the caret line
  visible, resize clamps the window, and offscreen rows use sentinel origins
  so accessibility reports zero bounds for hidden lines. `accessibilityRTFForRange:`
  builds real `NSFont` family/size/weight/italic runs. The macOS gate adds a
  10-line CRLF `Multiline` fixture (66 UTF-16 chars) with bold `alpha`, italic
  `betaé`, and a bold-italic run spanning `epsilon\r\nzeta`; it verifies
  `visible=0,28`, line ranges (`0,7`/`7,7`/`37,6`/`61,5`, beyond NSNotFound),
  zero hidden bounds, visible point-hit position, and parsed-back RTF fonts
  (Menlo bold 16 / italic 13 / bold-italic 14), then scrolls to line 10
  (`visible=43,23`, `insertion_line=9`), grows to 132px (`visible=14,52`), and
  shrinks to 50px (`visible=14,14`):
  `PASS: native NSAccessibility multiline CRLF line/range/bounds/position/RTF`,
  `PASS: native NSAccessibility multiline scroll visible range and caret`,
  `PASS: native NSAccessibility multiline resize reflow`,
  `macos-sprout-accessibility: ok`; macOS `gui`, `editor`, and `terminal`
  regressions remain green.
  Metadata/focus attributes are now exposed too: `accessibilityEnabled`
  (disabled state), `accessibilityFocused` (synced focus bit), recursive
  `accessibilityFocusedUIElement`, `accessibilityWindow`,
  `accessibilityRoleDescription`, `accessibilityLanguage` (parsed from packed
  sync metadata), and help in `axmeta` snapshot rows. `sgSetAccessibleState`
  posts `NSAccessibilityFocusedUIElementChangedNotification` on focus-bit
  changes, while metadata-only `sgSetAccessibleRole` calls no longer reset
  state/actions. The gate disables `Explorer`, focuses `Open folder`, requires
  the notification count to increase, and checks `axmeta` for
  button/notes/label (`enabled`/`focused`/`help`/`language=seed`/
  `role_desc_ok`/`window_ok`) plus `axfocus label=Open folder`:
  `PASS: native NSAccessibility focus notification posted`,
  `PASS: native NSAccessibility metadata attributes and focus state`,
  `macos-sprout-accessibility: ok`; `macos-sprout-gui: ok` remains green.
  The external focus action is wired too: `setAccessibilityFocused:`/
  `sgRequestAccessibilityFocus` on `SGView` queues a native focus event (kind
  12); the portable backend validates visible/enabled/FOCUS-action semantics,
  updates `gui_core` focus, focuses the native child handle and resyncs AX
  window state. The gate drives `Notes` through
  `backend_test_accessibility_focus` (in-process `setAccessibilityFocused:`
  path), requires the notification count to increase, and verifies Notes
  `focused=1`, `Open folder` `focused=0`, `axfocus label=Notes`:
  `PASS: native NSAccessibility external focus action`,
  `macos-sprout-accessibility: ok`; `macos-sprout-gui: ok` remains green.
  Disabled controls now advertise no `AXPress` action and reject
  `accessibilityPerformPress`/focus requests; the gate adds a disabled
  `Unavailable` button, verifies `enabled=0` metadata and expects both press
  and focus test hooks to fail:
  `PASS: native NSAccessibility disabled button rejects press/focus actions`,
  `macos-sprout-accessibility: ok`; `macos-sprout-gui: ok` remains green.
  An external `ax_probe.sd` process now implements the real AXObserver client
  (`AXUIElementCreateApplication`, recursive AX label lookup,
  `AXObserverAddNotification(kAXValueChangedNotification)`, AX set value and
  CFRunLoop delivery check) and is spawned/pumped by
  `sgp_test_run_external_ax_probe`. On both Macs the probe is currently blocked
  by macOS TCC (`AXIsProcessTrusted()==false`, gate prints
  `SKIP: external AXObserver probe requires macOS Accessibility permission for
  the probe binary`); granting Accessibility permission to the probe binary or
  parent runner is required for the external PASS marker. List/tab widgets now
  sync item labels/selection through `gui_platform_window_accessible_items`
  (`sgp_window_accessible_items`) and vend virtual `SGAXListItem`
  `NSAccessibilityElement` children (`AXRow`/`AXRadioButton`, parent, frame,
  selected), with `accessibilityRows`/`accessibilityRowCount`/
  `accessibilitySelectedChildren` and `RowCountChanged`/`LayoutChanged`/
  `SelectedChildrenChanged` notifications; the gate snapshot asserts
  `axitem role=AXRow label=...` and `axlist label=Files rows=3 selected=1
  selected_label=beta.md children=3 selected_count=1`, then adds `delta.txt`
  and selects `alpha.txt` (`PASS: native NSAccessibility list items, selection
  and row/selection notifications`). Enabled virtual list items also expose
  `NSAccessibilityPressAction`; `accessibilityPerformPress` queues kind 14 for
  the parent list/item index, the portable backend selects it and posts
  `GUI_EVENT_LIST_ACTIVATE`; the gate presses `gamma.rs`, receives event 2 and
  checks `rows=4 selected=2 selected_label=gamma.rs`:
  `PASS: native NSAccessibility list item AXPress activation`. Selected sets
  sync as comma-separated indices into `NSIndexSet`, `accessibilitySelectedChildren`
  returns all selected items, and the gate's `gui_list_select_all` checks
  `rows=4 selected=0 ... selected_count=4` with every item `selected=1`:
  `PASS: native NSAccessibility list SelectAll multi-selection`. Styled AX
  metrics now measure real per-run fonts (`sgStyledAttributedStringForRange:`),
  dynamic line heights (`sgLineHeightForRange:`) and styled hit-testing
  (`sgHitInLine:`); the `BigLine` fixture (Menlo size 24) prints
  `axstyled label=BigLine ... width_ok=1 height=24.0` and
  `PASS: native NSAccessibility styled bounds and dynamic line height`.
  Styled multi-line AX line/range metrics
  now group spans by logical line and offscreen sentinels remain within
  platform bounds. VoiceOver observer clients remain to be validated;
  `gui_gates.sd accessibility` verifies
  the native tree (including `AXTextField` + `AXSecureTextField` subrole,
  `value=readyéか`, masked `value=******`, hidden filtering) and presses
  `Open folder` through NSAccessibility: `macos-sprout-accessibility: ok` on
  `macos-arm64` and `macos-x86-64`.
- **Windows UIA WindowPattern:** the top-level window provider attached to
  the main HWND implements `IWindowProvider` (`UIA_WindowPatternId`,
  `UIA_IsWindowPatternAvailablePropertyId`, `UIA_WindowControlTypeId`):
  `SetVisualState` maps `Normal`/`Maximized`/`Minimized` to native
  `ShowWindow`, getters report style/exstyle flags, visual/interaction state,
  and `WaitForInputIdle` reports ready immediately (in-process provider), while
  `Close` posts `WM_CLOSE`. The provider raises
  `UIA_WindowWindowVisualStatePropertyId` and
  `UIA_WindowWindowInteractionStatePropertyId` property-changed events on
  state changes, both from `SetVisualState` and from external window changes
  observed through the root subclass (`WM_SIZE`/`WM_SHOWWINDOW`/
  `WM_WINDOWPOSCHANGED`). The external UIA client validates initial state,
  property values, all three visual state transitions, emitted state events
  and direct external `ShowWindow` transitions without closing the fixture:
  `PASS: external IUIAutomation WindowPattern state transitions`,
  `PASS: external IUIAutomation WindowPattern property changed events`,
  `PASS: external IUIAutomation WindowPattern external ShowWindow events`.
- **Windows UIA LegacyIAccessiblePattern:** main and item providers implement
  `ILegacyIAccessibleProvider` mapping MSAA role/state/name/value/help,
  `CurrentDefaultAction`, `DoDefaultAction`, `Select` and `SetValue`; the
  external UIA client validates button/edit/list-item properties, edit
  `SetValue` and restore, and list-item default-action selection:
  `PASS: external IUIAutomation LegacyIAccessiblePattern properties and default action`.
  `GetCurrentSelection` is validated end-to-end as an
  `IUIAutomationElementArray`: one selected `gamma.rs`, empty selection for the
  leaf item, two items (`alpha.txt`,`gamma.rs`) after
  `Select(SELFLAG_ADDSELECTION)`, and one item again after default-action
  reset:
  `PASS: external IUIAutomation LegacyIAccessiblePattern GetCurrentSelection array`.
- **Windows UIA ItemContainerPattern:** list and tab providers implement
  `IItemContainerProvider` with `FindItemByProperty` matching next-item and
  item properties (`Name`, `SelectionItemIsSelected`, `PositionInSet`,
  `ControlType`). The external UIA client validates availability, resolves
  `beta.md` at position 2, walks to `gamma.rs`, finds a selected item and
  verifies missing names return no element:
  `PASS: external IUIAutomation ItemContainerPattern FindItemByProperty`.
- **Windows native IMM32/TSF IME gate:** `gui_gates.sd windows-ime` builds
  `sprout_win32.dll`/`libseed_gui_windows.dll`, compiles `ime_gate.sd` and runs
  its Windows branch on the interactive desktop. `win32_test_ime_begin` opens
  and verifies the native IMM32 context (`ImmGetContext`, `ImmSetOpenStatus`,
  `ImmSetCompositionWindow`/`ImmGetCompositionWindow` point round-trip) and
  starts a native RichEdit TSF composition; `commit` ends the composition and
  delivers `WM_IME_CHAR` (document `>` -> `>あ` -> `>あx`); cancel removes the
  composition (`>あxかな` -> `>あx`) and clears the model pre-edit. The gate
  also composes `ka`, validates the candidate window/`ITfCandidateListUIElement`
  fixture and selection update, and commits selected candidate 2 (`蚊`) to
  `>蚊`. Evidence:
  `PASS: native Windows IMM32 context/position round-trip and WM_IME_CHAR commit`,
  `PASS: native Windows TSF RichEdit composition pre-edit/commit/cancel`,
  `PASS: native Windows TSF candidate window and ITfCandidateListUIElement`,
  `windows-sprout-ime: ok`. Limitation: production installed TSF IME engines
  remain outside the fixture.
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
IBus engine, the TSF candidate fixture and macOS marked-text/opt-in
`interpretKeyEvents` gate; further real-content Orca
item/tree navigation beyond button/entry/list-widget focus, model-mutating
Selection/clear, Down-key item selection speech, Enter activation,
Linux/macOS/Windows list-item activation and list multi-select SelectAll
(native Windows ListBox extended selection plus UIA propagation delivered;
deeper tree actions remain open), and remaining text
attribute gaps (native per-run rendering is delivered for Windows RichEdit
and for portable Linux/macOS family/size/weight/italic/underline/
strikethrough, foreground/background, scaled super/subscript glyphs,
dynamic styled line heights and styled macOS AX bounds/hit metrics are
delivered; widget-level
direction/wrap-mode/justification; multi-selection is capped at 4
non-overlapping ranges); full
NSAccessibility/VoiceOver external notifications and remaining
text/selection/parameterized interfaces on macOS (list/tab child elements and
selection/row-count notifications are now delivered; per-run
attributed-string/style-range, selection/read including provider-side
multi-selection ranges up to 4 non-overlapping ranges,
visible-character-range, line/index/range, bounds/frame, moved/resized
notifications, RTF/position/insertion methods are delivered) and an external
AX client action; full Windows UI Automation
provider mapping for native multi-caret rendering/editing (provider-side
multi-selection collections up to 4 non-overlapping ranges are delivered,
secondary ranges are highlighted via `CHARFORMAT2W`, and up to 4 degenerate
carets plus non-degenerate selection ranges support printable/`WM_IME_CHAR`/
`WM_PASTE`/Backspace/Delete replacement/removal, secondary-caret painting and
8-level batch `WM_UNDO`/`EM_REDO`), additional
per-run text
attributes beyond the model's font runs (per-run underline/strikethrough and
uniform `Culture` are delivered), richer list/edit
child control patterns/events
beyond SelectionPattern/SelectionItemPattern/ScrollPattern/ScrollItemPattern/
ItemContainerPattern/LegacyIAccessiblePattern/WindowPattern and fragment
children on list/tabs, and additional UIA events beyond the
tested button and list/tab item InvokePattern, StructureChanged single
add/remove on list/tabs (clear ChildrenInvalidated implemented but not
separately probed), edit
ValuePattern/ValueChanged/TextChanged, TextPattern
attributes/selection event/per-run font attributes/mixed-range reserved
values/FindAttribute/range units/multi-selection, list/tab selection
patterns/fragment discovery/ScrollPattern/selection item+added+invalidated
events/Invoke event/SelectionItemIsSelected+IsEnabled+Name+IsOffscreen+HelpText
+BoundingRectangle property-changed events, resized bounds and MSAA snapshot;
and one real assistive-client action per desktop target (Linux external libatspi
action/text/editing/clipboard/events and real Orca session are met; macOS gate uses the in-process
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

Android slice delivered (2026-12-19): `seed-libs/gui_platform/src/gui_backend_android.sd`
is a pure-Seed Android backend over the shared `gui_core`/`gui_mobile` model
(no Java/UIKit-specific raster): it owns surface size/density/slop, binds a
`gui_core` window, queues validated Android lifecycle events, dispatches
touch/key/IME events, drains `GuiMobileFrame`s, applies tap focus/activation
and focused IME pre-edit, and renders the bound `gui_core` tree with the
deterministic 31-multiplier checksum. `seed-libs/gui_platform/tests/gui_backend_android_test.sd`
exercises lifecycle refusal/teardown, surface validation, button tap
focus/activation, text focus/IME pre-edit/cancel, key dispatch, render pixel
checks and no-window fail-closed rendering (`ok`).
`seed-apps/seed-garden/tests/android_garden_smoke.sd` builds the real Seed
Garden board through `gui_core` and feeds lifecycle/touch/key/IME through
`gui_backend_android`; run as a standalone `android-arm64` Seed ELF on the
arm64 `macmini` emulator it prints the same frame as the host:
`android-garden-render board=1 score=900 moves=21 checksum=290078498
pixels=32270 image=174162038 painted=66 backend_checksum=174162038 ppm=ok`
and `android-garden-render: ok`. New
`seed-apps/seed-garden/tests/android_garden_gate.sd` compiles/run the host
reference, compiles the `android-arm64` ELF, starts and stops the AVD when no
device is online (`SEED_ANDROID_AVD`), pushes/runs it via adb and compares
stdout and PPM bytes: on both `seed-avd-arm64` and
`seed-avd-arm64-16k` it reported
`seed-garden-android-garden-gate: ok package=seed-garden abi=arm64-v8a
arch=aarch64 page_size=4096|16384 image=174162038 pixels=32270 painted=66
ppm_sha256=2dad77cb8fc1928d0710d20274ecf33ac12fc4befcd384d261422e4d70eacab7
host_equal=1`. The run also fixed `seedc` on macOS hosts: explicit
`linux-arm64`/`android-arm64` targets no longer fall through to the Darwin
host-default target and emit an erroneous libc/interpreter dependency.
Limits: this slice validates a standalone Android ELF executed via adb.

Android Activity/JNI slice delivered (2026-12-19): Android shared ELF
libraries for arm64 and x86-64 now carry a private 64 MiB Seed arena. The
arm64 writer emits `R_AARCH64_RELATIVE` relocations (`.rela.dyn`,
`DT_RELA`/`DT_RELASZ`/`DT_RELAENT`) for the heap cursor/end, desk pointer,
string descriptors and global buffers, and JNI export prologues point
`MA_GS`/x29 at the desk slot while publishing the stack floor (`sp - 7 MiB`)
in the pair's second word. The x86-64 `android-x86-64` mode emits
`R_X86_64_RELATIVE` entries for the same slots (heap addends patched after
the final data layout), extends the RW segment for the private arena, uses
RIP-relative desk/floor loads because Android ART owns `%gs` TLS, and
publishes the stack floor (`rsp - 7 MiB`) in each export prologue before the
frame guard.
`seed-apps/seed-garden/android/libseedgardengui.sd` exports JNI functions that
use the shared `garden.sd`/`gui_core`/`gui_mobile`/`gui_backend_android`
model, build the same 96x112 Seed Garden tree and render RGB pixels;
`SeedBackendActivity.java` hosts a `SeedBackendView` showing that bitmap,
forwards lifecycle/touch callbacks and logs
`SeedBackend render 96x112 checksum=174162038 native_checksum=174162038
painted=66`. `tools/package_android.sd` compiles all Java sources and packages
`libseedgardengui.so` beside `libseedgarden.so` for both ABIs (descriptor
`ui_activity`/`ui_library`); the legacy scalar `MainActivity` remains
unchanged. New `tests/android_backend_activity_gate.sd` accepts an optional
`[abi]` (default arm64-v8a; `x86_64` selects `seed-avd`), builds/installs/
launches `.SeedBackendActivity`, verifies the render checksum and a real
`adb shell input tap 90 535` (`touch action=1 pointer=0 x=8 y=24 rc=0
count=1`, rerender `touches=1 frame_target=1002`), then force-stops and
uninstalls. Evidence on the arm64 `macmini` host for both AVDs:
`seed-garden-android-backend-activity-gate: ok
package=org.seedlang.seedgarden activity=.SeedBackendActivity abi=arm64-v8a
arch=aarch64 page_size=4096|16384 image=174162038 painted=66 touches=1
frame_target=1002 private_arena=1 forced_stop=1 uninstalled=1`; evidence on
local Android 16 x86_64 `seed-avd`:
`seed-garden-android-backend-activity-gate: ok
package=org.seedlang.seedgarden activity=.SeedBackendActivity abi=x86_64
arch=x86_64 page_size=4096 image=174162038 painted=66 touches=1
frame_target=1002 private_arena=1 forced_stop=1 uninstalled=1`. Host
stack-floor gates: `seed-garden-android-x64-stack-floor-gate: ok
host=Linux/x86_64 ping=42 panic=stack_overflow status=1` and
`seed-garden-android-arm64-stack-floor-gate: ok host=Linux/qemu-aarch64
ping=42 panic=stack_overflow status=1`. Local MP5
regression: `seed-garden-android-package-gate: ok ... lifecycle=resumed
render=ok teardown=absent`. Limits: the legacy scalar `MainActivity` bridge
remains on both ABIs; production signing/store, NDK packaging and
physical-device gates remain open.

iOS slice delivered (2026-12-19): `seed-libs/gui_platform/src/gui_backend_ios.sd`
is the matching pure-Seed iOS backend over `gui_core`/`gui_mobile`, adding
view safe-area insets through `gui_lifecycle_set_insets` and exposing
`safe_width`/`safe_height` alongside the same surface/lifecycle/touch/key/IME
frame draining, tap focus/activate semantics, IME pre-edit/cancel and tree
render checksum. `seed-libs/gui_platform/tests/gui_backend_ios_test.sd`
verifies lifecycle refusal/teardown, surface resize, safe-area insets and
rejected oversized insets, tap focus/activation, text focus/IME, key events,
render pixels and no-window fail-closed rendering (`ok`).
`seed-apps/seed-garden/tests/ios_garden_backend_smoke.sd` builds the real Seed
Garden tree through `gui_core`, computes `safe=96x96` from insets
`8/8/0/0`, routes lifecycle/touch/key/IME via `gui_backend_ios` and renders
the same frame (`image=174162038`, `painted=66`); new
`seed-apps/seed-garden/tests/ios_garden_backend_gate.sd` compiles host and
`ios-simulator-arm64` binaries, boots/spawns the simulator device
(`SEED_IOS_DEVICE`, default `Seed iOS Test`), compares filtered render output,
checks the simulator PPM size and host PPM SHA-256, removes the device PPM and
shuts down a simulator it booted. Evidence on `macmini`:
`seed-garden-ios-backend-gate: ok package=seed-garden abi=ios-simulator-arm64
device="Seed iOS Test" image=174162038 pixels=32270 painted=66
ppm_sha256=2dad77cb8fc1928d0710d20274ecf33ac12fc4befcd384d261422e4d70eacab7
host_equal=1`. Swift/UIKit/CoreGraphics host binding delivered: `ios_garden_lib.sd`
exports `seed_garden_backend_render(out,width,height,insets)` (builds the same
`gui_core` tree, applies safe-area insets via `gui_backend_ios`, writes RGBA)
and `seed_garden_backend_tap(x,y)`; `SeedGardenBackendView: UIView` in
`ios_garden_app.swift` displays the CoreGraphics image in a real hosted view,
forwards touches and logs `backend-ui render reason=selfcheck
view=SeedGardenBackendView hosted=1 size=96x112 checksum=174162038` and
`backend-ui tap reason=selfcheck x=8 y=24 target=1002`. New
`tests/ios_garden_uikit_gate.sd` builds dylib + `SeedGarden.app`, installs/
launches on `Seed iOS Test`, verifies both logs + after-tap rerender +
screenshot, then terminates/uninstalls and shuts down the simulator:
`seed-garden-ios-backend-uikit-gate: ok package=org.seedlang.seedgarden
view=SeedGardenBackendView abi=ios-simulator-arm64 device=Seed iOS Test
image=174162038 painted=66 hosted=1 target=1002 screenshot=ok terminated=1
uninstalled=1`. Limits: VoiceOver semantics and production/system IME beyond
the existing UIKit control/model tests, device signing/store and
physical-device runs remain open.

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
