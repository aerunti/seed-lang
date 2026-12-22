# Changelog

All notable changes to Seed are recorded here. The project is alpha; the
`0.x` line makes no compatibility promise beyond what a release documents.

## [Unreleased]

### Fixed

- 2026-12-22: Seed modal dialogs in `gui_app`'s Windows backend: input,
  quick-open and a folder picker are built from the app's own widgets over
  the event loop, with a test hook (`gui_test_seed_dialogs`/
  `gui_test_dialog_answer`) so the notepad smoke drives them; the portable
  backend keeps its native dialogs and reports no Seed dialogs. Evidence:
  `sprout-notepad: ok` on Linux, macOS and Windows.
- 2026-12-22: `gui_app`'s Windows backend gained the event loop and input:
  neutral surface events map to app events (clicks focus the target and post
  button events, resize syncs the core layout, close posts the closed event,
  typed characters edit the focused text widget with a rune-aware caret and
  backspace). Modal Seed dialogs build on this next. Evidence:
  `sprout-notepad: ok (windows)`; the Linux and macOS gates use unchanged
  sources.
- 2026-12-22: Shared VT terminal emulator: the terminal grid, styles,
  scrollback, selection and feed logic moved out of the portable backend into
  `gui_app/src/seed_gui_backend/terminal_emulator.sd`, and the Windows surface
  backend now renders through it instead of raw text accumulation. Evidence:
  the notepad gate passes on Linux, macOS and Windows (`sprout-notepad: ok`).
- 2026-12-22: The notepad gate runner gained a `windows` mode: it finds mingw
  gcc (PATH or the WinGet package layout), builds the neutral GUI DLL and the
  legacy shim DLL the Windows target still imports, compiles `notepad.exe` for
  `windows` and requires the smoke line. The shim source is resolved across
  the `sprout`/`sprout-old` naming, and commands without an environment use
  `proc_capture` because `proc_spawn` is not supported on Windows. Evidence:
  `sprout-notepad: ok (windows)` on the Windows host; the `linux` and `macos`
  modes stay green.
- 2026-12-22: ConPTY child stdio on Windows: the shell is now started with
  `STARTF_USESTDHANDLES` and null std handles, so a parent with redirected
  stdio no longer leaks its handles into the child; the child attaches to the
  pseudoconsole and both its output and its stdin work. This is the pattern
  documented for node-pty/wezterm-style ConPTY hosts. The notepad's full
  smoke now passes on the Windows host (`sprout-notepad: ok`), and its echo
  fixture is portable (`cmd /c echo` on Windows). Linux and macOS gates stay
  green.
- 2026-12-21: task arenas reclaim fully dead older segments before a grow would
  exceed the 8 MiB budget, so the cap measures the live working set instead of a
  task's lifetime churn. Task segments carry a 32-byte header with the saved
  cursor. Gates: `gates-fast` 372/372, task-arena, task-allocator,
  arena-reclaim, tasks-threads, parallel-for, runtime-limits, limits and the
  `seed-libs/mem` test.
- 2026-12-20: macOS gate fixtures now compile with the workspace native
  `.build/seedc` binary instead of running the Seed bootstrap `seed0` over
  `compiler/seedc.sd`; the bootstrap path exceeded the 120 s fixture compile
  timeout on `macbook` x86-64. After the change both `macmini` (macOS 26.6.2)
  and `macbook` (macOS 14.8.9) pass `gui`, `accessibility` and `ime`
  (`macos-sprout-gui: ok`, `macos-sprout-accessibility: ok`,
  `macos-sprout-ime: ok`); Linux X11/headless Wayland revalidation also passed
  (`linux-sprout-gui: ok`, `linux-sprout-accessibility: ok`,
  `linux-sprout-ime: ok`, `linux-sprout-orca: ok`,
  `linux-sprout-wayland: ok`). External AXObserver remains a TCC skip
  (`SKIP: external AXObserver probe requires macOS Accessibility permission`).
- 2026-12-20: macOS NSAccessibility per-run bold/italic attributes now use
  the stable `AXFontBold`/`AXFontItalic` attributed-string keys directly
  instead of referencing macOS 26 SDK symbols that older Command Line Tools
  (macOS 14.8.9) lack. The macOS 14 shim builds and its AX snapshot reports
  `bold=1 italic=1` for the styled run. Final validation re-ran Linux X11
  `accessibility`, `ime` and `orca` (`linux-sprout-accessibility: ok`,
  `linux-sprout-ime: ok`, `linux-sprout-orca: ok`), headless Wayland
  (`linux-sprout-wayland: ok`), `macmini` (macOS 26.6.2) and `macbook`
  (macOS 14.8.9 x86-64, reachable again) `gui`, `accessibility` and `ime`
  (`macos-sprout-gui: ok`, `macos-sprout-accessibility: ok`,
  `macos-sprout-ime: ok`). External AXObserver still skips under TCC
  (`SKIP: external AXObserver probe requires macOS Accessibility permission`).
- 2026-12-20: Windows UIA Toggle state synced to `gui_core`:
  `IToggleProvider::Toggle` now posts `WM_SPROUT_TOGGLE_SYNC` to the root
  window; `window_proc` queues a poll event and the Windows backend reads the
  new `win32_widget_get_checked` / `gui_platform_win32_widget_get_checked` on
  the next event, reconciling `gui_core` checked state like splitters do for
  ExpandCollapse. The external probe leaves `Option` Off after a third Toggle;
  the gate verifies `gui_widget_is_checked(option)` is false and that the
  subsequent MSAA click toggles it On. Evidence on interactive Windows:
  `PASS: gui_core checked state synced from UIA Toggle events`,
  `windows-sprout-accessibility: ok` (`EXIT=0`); `windows-gui` remains
  `windows-sprout-gui: ok` (`EXIT=0`).
- 2026-12-20: macOS per-run font resolution is now cached per
  family/size/weight/italic key and falls back to Menlo (then
  `userFixedPitchFontOfSize:`) for monospace if
  `monospacedSystemFontOfSize:weight:` transiently returns nil. Previously
  `portable_gate` could measure one width during style layout and a different
  fallback width (for example system sans 16 vs monospaced 10) later in the
  same run, shifting pixel probes and producing intermittent
  `font family/weight/italic/underline pixels mismatch` failures. Arm64
  `macmini` (macOS 26.6.2) `gui_gates_arm64 gui` now passes 15/15 consecutive
  runs (`macos-sprout-gui: ok`).
- 2026-12-19: Android x86-64 shared exports now publish a real stack floor
  (`rsp - 7 MiB`) into the relocated floor slot before the frame guard, avoiding
  `%gs` (owned by ART) and replacing the zero floor that let runaway recursion
  reach the OS guard page. New
  `seed-apps/seed-garden/tests/android_x64_stack_floor_gate.sd` builds an
  `android-x86-64` shared library and host consumer, checks ping `42` and
  requires a recursive internal call to exit status 1 with
  `seedc: stack overflow`:
  `seed-garden-android-x64-stack-floor-gate: ok host=Linux/x86_64 ping=42
  panic=stack_overflow status=1`. The x86_64 Activity gate was rerun after the
  change (`... abi=x86_64 arch=x86_64 page_size=4096 image=174162038
  painted=66 touches=1 frame_target=1002 private_arena=1 forced_stop=1
  uninstalled=1`).
- 2026-12-19: Android arm64 shared JNI exports now publish the stack floor
  (`sp - 7 MiB`) into the desk pair's second word (`MA_GS`/x29 + 8) in the
  per-export prologue, so `gs:[8]` is no longer zero when a shared ELF is
  loaded by ART. New `seed-apps/seed-garden/tests/android_arm64_stack_floor_gate.sd`
  builds an `android-arm64` shared library plus an AArch64 C/JNI harness and
  runs it under `qemu-aarch64`: `seed-garden-android-arm64-stack-floor-gate:
  ok host=Linux/qemu-aarch64 ping=42 panic=stack_overflow status=1`. Both
  arm64 Android Activity gates were rerun afterwards (`abi=arm64-v8a
  arch=aarch64 page_size=4096|16384 image=174162038 painted=66 touches=1
  frame_target=1002 private_arena=1 forced_stop=1 uninstalled=1`).
- 2026-12-19: Android arm64 shared ELF libraries now get a private Seed runtime
  arena instead of the zero-size shared heap: `ma_write_linux_shared_elf`
  subtracts the translator pseudo base from data pointer slots and emits
  `R_AARCH64_RELATIVE` relocations (plus `.rela.dyn` section/dynamic tags
  `DT_RELA`/`DT_RELASZ`/`DT_RELAENT`) for the heap cursor/end, desk pointer,
  string descriptors and global buffers, and JNI export prologues point
  `MA_GS`/x29 at the desk-pointer slot instead of heap base. This makes
  allocating Seed code (`List`, strings, `Buf`, `gui_core`/`gui_mobile`)
  callable from a shared library loaded by Android ART; validated by the
  arm64-v8a Activity gate rendering the `gui_core` tree (`checksum=174162038`)
  and handling a real tap. The legacy `libseedgarden.so`/`MainActivity`
  x86_64 scalar bridge remains scalar; the x86_64 Activity path is covered
  by the new `android-x86-64` slice below.
- 2026-12-19: `seedc` on macOS hosts no longer lets its host-default target
  detection override an explicit `linux-arm64`/`android-arm64` target
  (`g_linux_arm64 == 0` guard). Before this fix an `android-arm64` executable
  compiled on the arm64 Mac picked up Darwin host call tweaks and emitted a
  dynamic ELF depending on `libc.so.6` with a broken Android linker path;
  the standalone Seed Garden Android smoke now emits a static AArch64 ELF with
  no interpreter dependency and runs on both arm64 Android 16 emulators.
- 2026-12-18: shared ELF libraries emit `.dynstr` and `.dynamic` section
  headers (Android's linker looks up `.dynamic` by name and requires its
  `sh_link` to index a `SHT_STRTAB` section), and exported functions of a
  shared ELF preserve the SysV callee-saved registers `rbx`, `r12`-`r15`, so
  foreign hosts (JNI/ART) can call them safely. Validated by the Linux
  `gates-fast` suite and by a Seed-backed JNI activity on the Android 16
  x86_64 emulator (`SeedJNI nativeAdd(20,22)=42`).
- 2026-12-18: the Linux X11 shim waits (bounded) for a window to become
  viewable before `XGetImage`, so `gui_platform_window_pixel` no longer
  raises `BadMatch` on a just-mapped window under load.

### Added

- 2026-12-22: Seed-side stack preference store: `gui_core_stack_encode`/
  `gui_core_stack_decode` serialize and restore a stack's child sizes (clamped
  by minimums), exposed through the GUI layer and backends. The workbench
  saves the shell rows/columns on close and restores them on startup under the
  user home, replacing the native splitter registry for widths; the
  windows-workbench smoke saves, resizes and restores the explorer width
  (`PASS: shell stack preferences persist through the Seed store`).
  `gui_core_stack_resize` now reapplies the target group (it previously
  reapplied group 0, so grouped resizes did not move) and accepts window
  containers. Evidence: `windows-workbench` green up to its pre-existing
  LSP/Redo smoke, `linux-sprout-gui: ok`, `sprout-notepad: ok` on Linux and
  macOS, `gui_core_test` ok.
- 2026-12-22: The Windows workbench shell is Seed-driven: the splitter tree and
  its splitters are gone from the workbench, region panes are arranged by
  window-level grouped stacks (a rows group for top bar, body slot, terminal
  and status; a columns group inside an invisible layout-only slot), and
  `backend_window_region_size` reads the `gui_core` model instead of the
  native tree. The neutral Windows backend gained a raw client-extent query so
  the shim's main window can be measured without growing the frozen shim, and
  splitter call sites now map to pane visibility and stack resizes. Evidence:
  the `windows-workbench` gate keeps every stack marker and the terminal
  layout smoke (only its pre-existing LSP/Redo smoke fails); the old Linux
  portable gate is `linux-sprout-gui: ok`; the notepad gate is
  `sprout-notepad: ok` on Linux and macOS.
- 2026-12-22: Layout-only widgets in `gui_core`/`gui_app`: a widget can take
  part in stack sizing while the backend keeps its native window hidden and
  skips moving it (`gui_core_widget_set_layout_only`,
  `gui_widget_set_layout_only`). Together with window-level grouped stacks and
  within-slot rects this completes the flat-pane shell primitives: an
  invisible slot claims the body rect for a nested group without introducing
  containers that would break Windows region assignment. Covered by
  `gui_core_test.sd` (flag stored, slot keeps its rect and still participates).
  Evidence: `sprout-notepad: ok` on Linux and macOS.
- 2026-12-22: Window-level grouped stacks in `gui_core`: a stack can now run
  on a window (flat direct children, no containers), select children by
  `stack_group`, and take an explicit rect from a slot widget
  (`gui_core_layout_stack_group`/`gui_core_layout_stack_within`). This is the
  Seed-owned layout primitive the Windows shell needs while region panes must
  stay direct children of the main window. Stacks record their group and the
  boundary/resize/visibility paths follow it; covered headlessly by
  `gui_core_test.sd` (grouped window rows, ungrouped child untouched, nested
  group within a slot). Evidence: `sprout-notepad: ok` on Linux and macOS; the
  Windows workbench gate keeps its stack markers (only its pre-existing
  LSP/Redo smoke fails).
- 2026-12-22: The restarted Sprout notepad gained a command palette and
  editor actions: the Palette toolbar button offers Undo, Redo, Go to Line,
  New Document, Find and Replace All through the quick-open dialog, the
  Find/Replace toolbar paths were factored into shared helpers, and the smoke
  covers an undo/redo round trip over a programmatic edit plus go-to-line
  caret movement. Evidence: `sprout-notepad: ok` on Linux and on macOS
  (macmini).
- 2026-12-22: Split-view drag wired to the generic stack core: pointer motion
  and release from the portable backend are posted as
  `GUI_EVENT_POINTER_DRAG`/`GUI_EVENT_POINTER_RELEASE` with
  `gui_pointer_position`, and the notepad resizes the two editor panes
  through `gui_layout_stack_resize` (`gui_core_stack_boundary`/`resize`) when
  a drag starts near their boundary, clamped by the pane minimums. The split
  uses one growing and one preferred pane, which the core can resize.
  Evidence: `sprout-notepad: ok` on Linux and on macOS (macmini).
- 2026-12-22: The restarted Sprout notepad gained an SSH slice: `~/.ssh/config`
  Host aliases are parsed in Seed (wildcard patterns skipped) and offered
  through the quick-open dialog; the chosen host opens an `ssh` session in the
  PTY terminal panel. The smoke covers config parsing and a remote-style
  session with a fixture command (real ssh needs credentials), and the
  terminal opener is now shared by shell and SSH sessions. Evidence:
  `sprout-notepad: ok` on Linux and on macOS (macmini).
- 2026-12-22: The restarted Sprout notepad gained an AI panel slice:
  provider, model and masked key inputs with a settings save action (kept in
  memory; the key is never logged), a read-only conversation view and a prompt
  row, arranged by a column stack; `src/ai_fixture.sd` is a deterministic
  stand-in model client until the provider network slice lands. Evidence:
  `sprout-notepad: ok` on Linux and on macOS (macmini).
- 2026-12-22: The restarted Sprout notepad gained an LSP slice: `src/lsp.sd`
  implements Content-Length framing, framed-message extraction, didOpen
  request building and publishDiagnostics parsing into severity/range/message
  plus the editor ranges string; `src/lsp_fixture.sd` is a stand-in language
  server (in-process until the runtime exposes caller-held stdio pipes) that
  reports TODO markers. A Diagnostics toolbar action fills the problems list
  and the editor diagnostics. Evidence: `sprout-notepad: ok` on Linux and on
  macOS (macmini).
- 2026-12-22: The restarted Sprout notepad gained a Markdown preview pane: a
  toolbar toggle shows a second text widget in the editor area that renders
  the active document through `seed-libs/markdown` (`md_render`), re-rendering
  on edits and tab switches while visible. Evidence: `sprout-notepad: ok` on
  Linux and on macOS (macmini).
- 2026-12-22: The restarted Sprout notepad gained a real terminal panel: a
  bottom pane (Ctrl+J) hosting a PTY shell session through
  `gui_platform_terminal_*`, with its output fed into the terminal surface and
  the command line forwarded to the shell. The macOS shim's terminal close now
  reaps with a bounded `WNOHANG` wait after killing the process group, so a
  shell that changed its process group cannot hang the UI thread. Evidence:
  `sprout-notepad: ok` on Linux and on macOS (macmini).
- 2026-12-22: The restarted Sprout notepad gained a file explorer: a left
  panel with an Open Folder button (native folder picker) and a sorted list
  of the folder's entries (folders marked with `/`, activation opens a file
  as a tab or descends into a folder). The smoke lists a fixture folder,
  opens a file from it and descends into a subfolder. Evidence:
  `sprout-notepad: ok` on Linux and on macOS (macmini).
- 2026-12-22: The restarted Sprout notepad gained a split editor view: the
  editor area is a columns stack with two text panes, the second pane is
  hidden until Split is toggled, Next Pane moves the active editor (and tab
  switches/saves read from it), and a hidden pane releases its space. While
  doing this, the app started driving its own layout from the real window
  size through the new `gui_window_size` API, because the portable backend
  only reflows anchors on an actual window resize (a hidden smoke window
  never resized, leaving the root 0x0). Evidence: `sprout-notepad: ok` on
  Linux and on macOS (macmini).
- 2026-12-22: The restarted Sprout notepad gained dirty markers and tab
  closing: editing a document prefixes its tab with `*`, saving clears it,
  and closing is refused while dirty; closing a clean tab removes it and
  activates the neighbor. Shortcuts use the events the GUI contract already
  exposes (Ctrl+N creates an untitled document, Ctrl+J focuses the find
  field). Evidence: `sprout-notepad: ok` on Linux and on macOS (macmini).
- 2026-12-22: The restarted Sprout notepad gained multi-document tabs:
  opening a file adds a tab and activates it, tab selection switches
  documents while storing the previous editor text, and saving writes the
  active document. The smoke covers two documents, activation and switching,
  on top of the text/find/replace checks. Evidence: `sprout-notepad: ok` on
  Linux and on macOS (macmini).
- 2026-12-22: The restarted Sprout notepad gained a pure-Seed gate runner
  (`seed-apps/sprout/tests/gates.sd`): it builds the `gui_platform` native
  shims for the host (X11/Wayland on Linux, AppKit on macOS), compiles the app
  and requires its smoke line, all argv-structured through `seed-libs/process`
  with no shell. Evidence: `sprout-notepad: ok` on Linux and on macOS
  (macmini, `MAC_GATE_EXIT=0`).
- 2026-12-22: GUI consumer restart: the Sprout workbench moved to
  `seed-apps/sprout-old` and `seed-apps/sprout` restarted as a cross-platform
  notepad. The app-facing GUI layer (`seed_gui.sd` plus the shared Linux/macOS
  backend) was promoted to the new `seed-libs/gui_app` package so the new app
  does not depend on the archived tree. The notepad smoke runs on Linux
  through the portable backend:
  `PASS: notepad text round trip, find and status on the generic GUI layer`.
- 2026-12-21: Preview toolbar stack and extent mirroring: the preview target
  and PDF controls are a row stack behind their own container
  (`PASS: preview toolbar stack tracks the region`, in both the no-PDF and
  PDF-controls states), and `gui_core_widget_set_extent` updates only a
  widget's resolved size so the Windows backend can mirror native geometry
  without destroying a container's anchor and spec. Stack reapplication on
  visibility change is scoped to the containing stack. Evidence:
  workbench gate green up to its pre-existing LSP/Redo smoke, `linux-sprout-gui: ok`.
- 2026-12-21: Nested stack refresh and the preview body: `gui_layout_refresh`
  (backend portable/Windows) reapplies every stack of a window in registration
  order, mirroring each container's native geometry first, and the workbench
  event poll calls it so stacks nested inside anchored panels stay in sync.
  The preview content/image area is now a stack behind its own container
  (`PASS: preview body stack tracks the content area`). The Windows visibility
  path mirrors the panel size before reapplying its stack. Evidence:
  `windows-sprout-gui: ok` before the shell blocker, workbench gate green up to
  its pre-existing LSP/Redo smoke, `linux-sprout-gui: ok`,
  `macos-sprout-gui: ok`.
- 2026-12-21: Stack shell validated on the portable backend:
  `portable_gate.sd` builds a nested stack shell (top row plus body columns),
  verifies the pane rects, hides a side pane so the main pane takes the space,
  and resizes the boundary through `gui_layout_stack_resize` (now exposed by
  `seed_gui.sd`/`seed_gui_backend.sd` and implemented by the portable and
  Windows backends on top of `gui_core_stack_resize`). The visibility path
  now stores the reapplied stack before syncing native bounds. Evidence:
  `linux-sprout-gui: ok`, `macos-sprout-gui: ok`, `windows-sprout-gui: ok`.
- 2026-12-21: Sprout-to-stack migration, third slice: the right panel is a
  stack (fixed 36px tab row on top, the visible tab content grows) and stack
  children now reapply their own stack when visibility changes
  (`gui_core_stack_reapply`/`gui_core_stack_parent`), with the portable and
  Windows backends resyncing the affected panel's native bounds. The
  workbench terminal layout smoke asserts the tab row, the content rows and
  the tab switch (preview shown, header re-laid out, agent restored).
- 2026-12-21: Stack interaction core in `gui_core`
  (`gui_core_stack_boundary` + `gui_core_stack_resize`): 1-based boundary
  hit-testing with tolerance along the stack main axis, and a resize that
  trades space between the two neighbors, clamps by both minimums, rejects
  resizing between two growing widgets and reapplies the stack. This is the
  generic drag foundation for moving Sprout's shell splitters into Seed;
  covered headless by `gui_core_test.sd` (row and column stacks, clamping,
  grow absorption and rejection cases).
- 2026-12-21: Sprout-to-stack migration, second slice: the Sprout explorer
  panel is laid out by nested stacks instead of legacy anchors (header row
  with Open growing and Refresh fixed, file list growing, context button
  pinned to the bottom) and its width/height cache drives reapplication.
  `backend_layout_stack` now translates model-absolute child rects into
  parent-relative native coordinates in the portable and Windows backends,
  and the Windows backend mirrors the native panel size into the model before
  stacking because the native shim owns geometry. The workbench terminal
  layout smoke asserts the result (`PASS: explorer stack header, list and
  context rows track the region`). The same slice moves the agent and preview
  header rows to row stacks behind header sub-panels (label grows, buttons keep
  preferred widths, mode button hidden on narrow panels), with the reapply
  cache keyed on the header's own width so hidden panels get laid out when
  shown (`PASS: agent and preview header stack rows track the region`). The
  editor panel now also uses a rows stack (tab strip 28 on top, editor surface
  growing below, padding/gap 4 keeping the old top edge at 36) with a
  width+height cache (`PASS: editor stack tab strip and surface track the
  region`). Evidence: `linux-sprout-gui: ok`, `macos-sprout-gui: ok`; the
  workbench gate still fails at its pre-existing LSP/Redo smoke, identical on
  HEAD.
- 2026-12-21: Sprout-to-stack migration, first slice: generic stack layout is
  now part of the public GUI API on every backend
  (`gui_widget_set_constraints` + `gui_layout_stack` in `seed_gui.sd`,
  `seed_gui_backend.sd`, the portable Linux/macOS backend and the Windows
  backend, which syncs each placed child's native rect). `gui_core_test.sd`
  adds the G1 equivalence test proving nested stacks reproduce the
  splitter-tree shell (top bar, explorer, editor, agent, terminal) at widths
  900, 1010, 1011, 1100, 1320 and 1920, including the collapse boundary;
  `portable_gate.sd` and `windows_gate.sd` exercise the stack through the real
  backends. Evidence: `linux-sprout-gui: ok`, `windows-sprout-gui: ok`,
  `macos-sprout-gui: ok`.
- 2026-12-21: Generic GUI first, Sprout second (direction correction): the
  normative contract now lives in `seed-libs/gui_core/GUI_SPEC.md` — layered
  Seed packages (`gui_core` model/layout/render/events/semantics,
  `gui_platform` target contract, thin per-target translations), no product
  logic in native code, and `sprout_win32.c` frozen as legacy reference
  instead of a growing Windows backend. First implementation slice:
  constraint-based stack layout in `gui_core`
  (`gui_core_widget_set_constraints` + `gui_core_layout_stack` with
  preferred/minimum/grow/shrink-priority semantics, collapse of the
  highest-shrink item, hidden-child zeroing and deterministic placement),
  covered headless by `gui_core_test.sd` at wide and narrow widths. Stack
  configuration now persists in the model (`GuiState.stacks`) and reapplies
  automatically on `gui_core_window_resize`/`gui_core_layout_apply` after
  anchor reflow, so callers no longer reapply stacks manually after resize;
  the resize path is covered by `gui_core_test.sd` at wide and narrow
  widths without manual stack calls.
- 2026-12-21: Windows UIA `TextRangeProvider.ScrollIntoView(align_to_top)` and
  RichEdit visible-range offset conversion: `GetVisibleRanges` now converts
  RichEdit internal collapsed-CRLF line offsets to expanded UIA offsets
  (fixing viewport ranges starting mid-line), and `ScrollIntoView(TRUE)`
  converts the range start to internal coordinates and uses
  `EM_EXLINEFROMCHAR`/`EM_LINESCROLL` to align the target line to the top.
  The external UIA probe scrolls a 40-line RichEdit document to `line 30` and
  verifies the first visible range starts with `line 30` and excludes
  `line 0`:
  `PASS: external IUIAutomation TextPattern ScrollIntoView align_to_top`.
  Evidence: `windows-sprout-accessibility: ok` (`EXIT=0`),
  `windows-sprout-gui: ok` (`EXIT=0`, after resetting stale splitter values in
  `HKCU\Software\Aerun\Sprout`), `windows-sprout-ime: ok` (`EXIT=0`).
- 2026-12-21: Linux AT-SPI synthetic list-item geometry fix: list-item nodes
  now store list-relative bounds (`x=0`, `y=index*18`, `height=18`) instead of
  copying the parent list's coordinates, which previously double-offset item
  extents through ancestor summation. The external probe verifies `gamma.rs`
  extents relative to the list, item `Component.Contains`, and container
  `GetAccessibleAtPoint` returning the item:
  `ATSPI_ITEM_GEOMETRY name=gamma.rs x=list_y+36 height=18 hit=gamma.rs`.
  Evidence: `linux-sprout-accessibility: ok`, `linux-sprout-gui: ok`,
  `linux-sprout-ime: ok`, `linux-sprout-orca: ok`,
  `linux-sprout-wayland: ok`; `macbook` x86-64 remains `No route to host`.
- 2026-12-21: Linux real Orca Up-key navigation: `gui_gates.sd orca` now
  drives real X11 `Down`, `Up`, `Down` keys (`xdotool`) through the `Files`
  list (`alpha.txt` → `beta.md` → `alpha.txt` → `beta.md`), verifies each
  `GUI_EVENT_LIST_SELECTION` model update (`ORCA_SELECTED_BETA`,
  `ORCA_SELECTED_ALPHA`, `ORCA_RESELECTED_BETA`) and validates Orca 48.6
  speech output for repeated `alpha.txt.`/`beta.md.` items before `Return`
  activation. Marker:
  `ORCA_SESSION_OK title=1 button=1 notes=1 text=1 list=1 item=beta.md activate=1 up=alpha.txt`.
  Evidence: `linux-sprout-orca: ok`, `linux-sprout-accessibility: ok`,
  `linux-sprout-gui: ok`, `linux-sprout-wayland: ok`, `linux-sprout-ime: ok`;
  `macbook` x86-64 remains `No route to host`.
- 2026-12-21: Linux AT-SPI `Text.ScrollSubstringToPoint` target positioning:
  the provider now converts the requested `SCREEN`/`WINDOW`/`PARENT` point to
  widget-local coordinates and computes desired `scroll_top`/`scroll_left` so
  the substring start line/column appears at that target offset, queueing a
  kind-18 absolute scroll request clamped by the backend. The external probe
  verifies horizontal (`HScroll text` column 20 at local x `16`) and vertical
  (`Scroll text` line 4 at local y `0`) positioning:
  `ATSPI_TEXT_SCROLL_POINT x=16 y=0`. Evidence:
  `linux-sprout-accessibility: ok`, `linux-sprout-gui: ok`,
  `linux-sprout-ime: ok`, `linux-sprout-orca: ok`,
  `linux-sprout-wayland: ok`; macOS `macmini` revalidated
  (`macos-sprout-gui: ok`, `macos-sprout-accessibility: ok`,
  `macos-sprout-ime: ok`); `macbook` x86-64 remains `No route to host`.
- 2026-12-21: Linux AT-SPI horizontal text scrolling: the provider node now
  tracks `scroll_left` alongside `scroll_top`; `Component.ScrollTo` handles
  `LEFT_EDGE`/`RIGHT_EDGE`, `BOTTOM_RIGHT` scrolls to the rightmost column,
  `ANYWHERE` uses the caret column, and `ScrollToPoint` maps x/y to
  column/line; `Text.ScrollSubstringTo`/`ScrollSubstringToPoint` scroll to the
  substring start line/column. The portable backend adds `G_TEXT_SCROLL_X`,
  clamps horizontal offsets to the longest line and visible columns, draws
  text at the horizontal offset and resynchronizes `scroll_left` through
  `sgp_window_accessible_scroll(top,left)`; text geometry applies
  `scroll_left`. The fixture adds a 36-column `HScroll text` widget (80 px,
  9 visible columns) and the external probe verifies:
  `ATSPI_TEXT_HSCROLL initial=240 right=24 left=240 point=64 substring=64`.
  Limit: `Text.ScrollSubstringToPoint` still ignores the requested target point
  coordinates and scrolls the substring start line/column into view. Evidence:
  `linux-sprout-accessibility: ok`, `linux-sprout-gui: ok`,
  `linux-sprout-ime: ok`, `linux-sprout-orca: ok`,
  `linux-sprout-wayland: ok`; macOS `macmini` revalidated with the portable
  stub (`macos-sprout-gui: ok`, `macos-sprout-accessibility: ok`,
  `macos-sprout-ime: ok`); `macbook` x86-64 remains `No route to host`.
- 2026-12-21: Windows UIA `WindowPattern` external state events: the root
  provider subclass now tracks `WM_SIZE`/`WM_SHOWWINDOW`/
  `WM_WINDOWPOSCHANGED` and raises
  `UIA_WindowWindowVisualStatePropertyId`/`UIA_WindowWindowInteractionStatePropertyId`
  events when the window state changes outside `SetVisualState` (centralized
  state-diff helper avoids duplicate events). The external UIA probe resets
  its handler, calls `ShowWindow(root, SW_MAXIMIZE/SW_MINIMIZE/SW_SHOWNORMAL)`
  directly and observes all transitions:
  `PASS: external IUIAutomation WindowPattern external ShowWindow events`.
  Evidence: `windows-sprout-accessibility: ok` (`EXIT=0`),
  `windows-sprout-gui: ok` (`EXIT=0`, after resetting stale splitter values in
  `HKCU\Software\Aerun\Sprout`), `windows-sprout-ime: ok` (`EXIT=0`).
- 2026-12-21: Linux AT-SPI legacy text boundaries:
  `Text.GetTextAtOffset`/`GetTextBeforeOffset`/`GetTextAfterOffset` now build
  real boundary lists for `CHAR`, `WORD_START`/`WORD_END`,
  `SENTENCE_START`/`SENTENCE_END` and `LINE_START`/`LINE_END` and return
  at/before/after ranges with content and offsets instead of single-character
  fallbacks. The external libatspi probe verifies word, sentence, line and
  character at/before/after results on the punctuation/newline fixture:
  `ATSPI_TEXT_BOUNDARIES at_word=12:18 before_word=6:12 after_word=18:25 sentence_at=12:25 sentence_before=0:11 after_sentence=25:38 line_at=25:42 line_end=24:41 char=14:15 char_before=13:14 char_after=14:15`.
  Evidence: `linux-sprout-accessibility: ok`, `linux-sprout-gui: ok`,
  `linux-sprout-ime: ok`, `linux-sprout-orca: ok`,
  `linux-sprout-wayland: ok`; `macbook` x86-64 remains `No route to host`.
- 2026-12-21: Linux AT-SPI `Component.ScrollTo`/`ScrollToPoint`: text widgets
  now scroll vertically through the existing kind-15 line-scroll path:
  `TOP_LEFT`/`TOP_EDGE` scroll to line 0, `BOTTOM_RIGHT`/`BOTTOM_EDGE` to the
  last line, `ANYWHERE` to the caret line, and `ScrollToPoint` maps the
  requested `SCREEN`/`WINDOW`/`PARENT` y coordinate to a line. Visible non-text
  widgets return true as an already-visible no-op; invalid scroll/coordinate
  types return false. The external probe verifies bottom (`+0`), top (`+64`),
  point line 3 (`+16`), visible `Option` and invalid arguments:
  `ATSPI_COMPONENT_SCROLL bottom=0 top=64 point=16 visible=1 invalid=0`.
  Limits: horizontal scrolling is not modeled (`LEFT_EDGE`/`RIGHT_EDGE` are
  accepted no-ops for text). Evidence: `linux-sprout-accessibility: ok`,
  `linux-sprout-gui: ok`, `linux-sprout-ime: ok`, `linux-sprout-orca: ok`,
  `linux-sprout-wayland: ok`; `macbook` x86-64 remains `No route to host`.
- 2026-12-21: Linux AT-SPI `Accessible.GetAttributes` object attributes:
  the provider now returns `toolkit=Seed`, `toolkit-version=1.0`,
  `id=seed-<xid>` (or `seed-root`), `class=Seed<Role>`, `role=<role>`,
  `readonly`/`editable` on text/password nodes, `live=polite` on status nodes
  and configured `language` metadata instead of an empty dictionary. The
  external libatspi probe validates text, password, list and status nodes:
  `ATSPI_OBJECT_ATTRIBUTES toolkit=Seed class=SeedText role=textbox readonly=false editable=true language=seed status_live=polite password_class=SeedPassword list_class=SeedList`.
  Evidence: `linux-sprout-accessibility: ok`, `linux-sprout-gui: ok`,
  `linux-sprout-ime: ok`, `linux-sprout-orca: ok`,
  `linux-sprout-wayland: ok`; `macbook` x86-64 remains `No route to host`.
- 2026-12-21: Windows UIA `WindowPattern` property-changed events:
  `IWindowProvider::SetVisualState` now raises
  `UIA_WindowWindowVisualStatePropertyId` and
  `UIA_WindowWindowInteractionStatePropertyId` events when the native window
  changes state. The external UIA probe registers a property-changed handler
  on the root element and verifies `Maximized`/`Minimized`/`Normal` and
  `Running`/`ReadyForUserInteraction` notifications alongside the native
  transitions:
  `PASS: external IUIAutomation WindowPattern property changed events`.
  Evidence: `windows-sprout-accessibility: ok` (`EXIT=0`),
  `windows-sprout-gui: ok` (`EXIT=0`, after resetting stale splitter values in
  `HKCU\Software\Aerun\Sprout` to fixture defaults),
  `windows-sprout-ime: ok` (`EXIT=0`). Limit: events are emitted for
  provider-driven `SetVisualState` transitions, not external window-manager
  state changes.
- 2026-12-21: Linux AT-SPI `Text.GetStringAtOffset` granularities:
  `CHAR`, `WORD` (alphanumeric/non-ASCII runs with previous-word fallback on
  separators), `SENTENCE` (`.`/`!`/`?` terminators), `LINE` (`\n`/`\r\n`) and
  `PARAGRAPH` (blank-line separated) now return the correct content and
  start/end offsets. The fixture adds `Granular text` with punctuation,
  newline and blank-line content; the external libatspi probe verifies all five
  granularities:
  `ATSPI_TEXT_GRANULARITY char=G word=Gamma sentence=Gamma delta! line=Second line? End paragraph=Third para para0=0:41`.
  Evidence: `linux-sprout-accessibility: ok`, `linux-sprout-gui: ok`,
  `linux-sprout-ime: ok`, `linux-sprout-orca: ok`,
  `linux-sprout-wayland: ok`; `macbook` x86-64 remains `No route to host`.
- 2026-12-21: Linux AT-SPI `Component.SetPosition`/`SetSize`/`SetExtents`:
  non-top-level widget providers validate dimensions, convert the requested
  `SCREEN`/`WINDOW`/`PARENT` coordinates to parent-relative bounds and queue
  kind-16 position / kind-17 size requests. The portable backend applies
  `gui_core_widget_set_bounds`, moves the native X11 widget and resyncs the
  accessibility tree. The fixture `Move target` label (`100,10,25,12`) is
  moved with `SetPosition(30,40,PARENT)`, resized to `50x22`, transformed with
  `SetExtents(100,120,35,18,WINDOW)` (parent `50,60,35,18`), and restored,
  verified externally over libatspi/raw libdbus:
  `ATSPI_COMPONENT_TRANSFORM position=30,40,25,12 size=30,40,50,22 extents=50,60,35,18 restore=100,10,25,12`.
  Limits: top-level window transforms and `Component.ScrollTo`/`ScrollToPoint`
  remain unsupported; `SetExtents` uses raw libdbus in the probe because the
  libatspi wrapper takes seven arguments. Evidence:
  `linux-sprout-accessibility: ok`, `linux-sprout-gui: ok`,
  `linux-sprout-ime: ok`, `linux-sprout-orca: ok`,
  `linux-sprout-wayland: ok`; macOS `macmini` revalidated
  (`macos-sprout-gui: ok`, `macos-sprout-accessibility: ok`,
  `macos-sprout-ime: ok`); `macbook` x86-64 remains `No route to host`.
- 2026-12-21: Linux AT-SPI text scrolling and multiline geometry:
  `Text.ScrollSubstringTo`/`ScrollSubstringToPoint` validate character offsets,
  scroll kind and coordinate type, map the start offset to a line (UTF-8
  `\n`/`\r\n`) and queue a kind-15 scroll request; the portable backend
  applies `portable_text_scroll_to_line`, redraws the widget and resynchronizes
  the provider's `scroll_top` through `sgp_window_accessible_scroll`. Provider
  text geometry (`GetCharacterExtents`, `GetRangeExtents`, `GetOffsetAtPoint`,
  `GetBoundedRanges`) now models multiline text and scroll offset. The fixture
  adds a six-line `Scroll text` widget (height 48); the external probe checks
  line 4 at `+64` px, scrolls it to `+16`, restores line 0 to `+0`, and rejects
  invalid ranges/kinds:
  `ATSPI_TEXT_SCROLL before=64 after=16 point=0 invalid=0`. Limit:
  `ScrollSubstringToPoint` ignores the requested point x/y and scrolls the
  substring start line vertically (the probe calls it via raw libdbus because
  its libatspi wrapper takes seven arguments). Evidence:
  `linux-sprout-accessibility: ok`, `linux-sprout-gui: ok`,
  `linux-sprout-ime: ok`, `linux-sprout-orca: ok`,
  `linux-sprout-wayland: ok`; macOS `macmini` revalidated with the portable
  stub (`macos-sprout-gui: ok`, `macos-sprout-accessibility: ok`,
  `macos-sprout-ime: ok`); `macbook` x86-64 remains `No route to host`.
- 2026-12-21: Windows UIA `LegacyIAccessiblePattern.GetCurrentSelection`
  external coverage: `win32_uia_client_legacy_probe` now calls the client
  method on the list container and leaf item, validates one selected
  `gamma.rs`, an empty array for the leaf item, adds `alpha.txt` through
  the item legacy `Select(SELFLAG_ADDSELECTION)` to obtain two array
  elements (`alpha.txt`, `gamma.rs`), and restores one selection through
  `DoDefaultAction`:
  `PASS: external IUIAutomation LegacyIAccessiblePattern GetCurrentSelection array`.
  Evidence: `windows-sprout-accessibility: ok` (`EXIT=0`),
  `windows-sprout-gui: ok` (`EXIT=0`, after resetting stale splitter values in
  `HKCU\Software\Aerun\Sprout` to fixture defaults again),
  `windows-sprout-ime: ok` (`EXIT=0`).
- 2026-12-21: Linux AT-SPI coordinate-aware `Component` geometry:
  `GetExtents`, `GetPosition`, `Contains` and `GetAccessibleAtPoint` now use
  the shared `SCREEN`/`WINDOW`/`PARENT` conversion helper (invalid coordinate
  types clamp to screen). The Linux fixture adds a nested geometry panel at
  `50,60` and a `30x10` target at `10,20`; the external probe verifies
  parent/window/screen extents, `GetPosition`, `GetSize` and inside/outside
  `Contains` hits:
  `ATSPI_COMPONENT_GEOMETRY parent=10,20,30,10 window=60,80,30,10 screen_offset=0,0 contains=1`.
  Evidence: `linux-sprout-accessibility: ok`, `linux-sprout-gui: ok`,
  `linux-sprout-ime: ok`, `linux-sprout-orca: ok`,
  `linux-sprout-wayland: ok`. `macbook` x86-64 remains unreachable
  (`No route to host`).
- 2026-12-21: Windows UIA `WindowPattern`: the main top-level HWND now gets a
  UIA provider subclass implementing `IWindowProvider`
  (`UIA_WindowPatternId`, `UIA_IsWindowPatternAvailablePropertyId`,
  `UIA_WindowControlTypeId`). `SetVisualState` drives native
  `ShowWindow` (`Normal`/`Maximized`/`Minimized`), getters report
  can-maximize/can-minimize/is-modal/is-topmost/visual/interaction state, and
  `WaitForInputIdle` reports ready immediately for the in-process provider;
  `Close` posts `WM_CLOSE`. Root providers report window control type/name/
  class/metadata and no longer expose Invoke/Legacy button actions. The
  external UIA probe verifies pattern availability, properties,
  `WaitForInputIdle`, and Maximized/Minimized/Normal transitions with native
  `IsZoomed`/`IsIconic` validation and restore:
  `PASS: external IUIAutomation WindowPattern state transitions`. Evidence:
  `windows-sprout-accessibility: ok` (`EXIT=0`),
  `windows-sprout-gui: ok` (`EXIT=0`),
  `windows-sprout-ime: ok` (`EXIT=0`). The GUI smoke gate had stale persisted
  splitter values in `HKCU\Software\Aerun\Sprout`; resetting them to the
  fixture defaults made the baseline smoke pass with the new root provider.
- 2026-12-21: Linux AT-SPI `Text.GetBoundedRanges`: the provider groups
  consecutive 8x16 character cells intersecting the query rectangle (with
  screen/window/parent coordinate conversion) and applies `NONE`/`MIN`/`MAX`/
  `BOTH` clip types, returning `(iisv)` start/end/content ranges. The external
  probe calls `GetBoundedRanges` over libdbus (the libatspi wrapper has nine
  arguments, beyond Seed's six-argument FFI) with a straddling rectangle and
  verifies all four modes:
  `ATSPI_BOUNDED_RANGES none=0-3:rea min=1-3:ea max=0-2:re both=1-2:e`.
  Evidence: `linux-sprout-accessibility: ok`, `linux-sprout-gui: ok`,
  `linux-sprout-ime: ok`, `linux-sprout-orca: ok`,
  `linux-sprout-wayland: ok`. `macbook` x86-64 remains unreachable
  (`No route to host`); Windows/macmini only received docs/test sync (no
  runtime change).
- 2026-12-21: Linux AT-SPI text geometry: `GetCharacterExtents`/
  `GetRangeExtents` now honor screen/window/parent coordinates and compute
  start/width for the requested character/range using the provider's 8x16 text
  grid, while `GetOffsetAtPoint` maps points inside the node bounds to clamped
  character offsets (and -1 outside). The external probe verifies character
  `8x16`, range `[0,5)` width `40`, and point offset `2`:
  `ATSPI_TEXT_GEOMETRY char=8x16 range=40 offset=2`. Limit: grid approximation,
  not shaped font metrics. Evidence: `linux-sprout-accessibility: ok`,
  `linux-sprout-gui: ok`, `linux-sprout-ime: ok`, `linux-sprout-orca: ok`,
  `linux-sprout-wayland: ok`; `macbook` x86-64 remains `No route to host`.
- 2026-12-21: Linux AT-SPI `Component.GetAccessibleAtPoint`: the provider now
  walks active visible nodes, converts bounds for screen/window/parent
  coordinate types and returns the smallest/deepest node containing the query
  point as `(so)`. The external probe calls `GetExtents` on `Option`, asks for
  the center point and verifies the returned accessible is the button itself:
  `ATSPI_POINT_HIT name=Option role=button`. Evidence:
  `linux-sprout-accessibility: ok`, `linux-sprout-gui: ok`,
  `linux-sprout-ime: ok`, `linux-sprout-orca: ok`,
  `linux-sprout-wayland: ok`. `macbook` x86-64 remains unreachable
  (`No route to host`), so latest Linux-only/docs files could not be synced
  there.
- 2026-12-21: Linux AT-SPI `Component.GrabFocus`: `linux_accessibility.inc`
  queues kind-12 focus requests for active focusable widgets; the portable
  backend applies `gui_core_widget_focus`, native X focus and accessibility
  resync. The external probe focuses the `Option` button and verifies
  `ATSPI_FOCUS_ACTION role=button name=Option focused=1`. Evidence:
  `linux-sprout-accessibility: ok`, `linux-sprout-gui: ok`,
  `linux-sprout-ime: ok`, `linux-sprout-orca: ok`,
  `linux-sprout-wayland: ok`. macOS gates had passed on both hosts earlier in
  the slice; at the final sync `macbook` x86-64 became unreachable (`No route
  to host`), so the latest Linux-only/docs files could not be hashed there.
- 2026-12-20: Linux AT-SPI relation sets: portable accessibility sync now sends
  widget `labeled_by`/`described_by`/`flows_to`/`controller_for` relations and
  their inverses (`LABEL_FOR`, `DESCRIPTION_FOR`, `FLOWS_FROM`,
  `CONTROLLED_BY`) to `linux_accessibility.inc`, and
  `Accessible.GetRelationSet` returns `a(ua(so))` relation targets for active
  nodes. The Linux fixture adds `Notes field`, `Notes help` and `Ready status`
  widgets and links them to `Notes`/`Option`; the external probe verifies
  `ATSPI_RELATIONS labelled_by=Notes field label_for=Notes described_by=Notes help description_for=Notes flows_from=Notes field flows_to=Notes controller_for=Ready status controlled_by=Option`.
  Non-Linux platform modules expose no-op relation stubs. Evidence:
  `linux-sprout-accessibility: ok`, `linux-sprout-gui: ok`,
  `linux-sprout-ime: ok`, `linux-sprout-orca: ok`,
  `linux-sprout-wayland: ok`; macOS revalidated on both hosts
  (`macos-sprout-gui: ok`, `macos-sprout-accessibility: ok`,
  `macos-sprout-ime: ok` on `macmini` and `macbook`).
- 2026-12-20: Linux AT-SPI checkable/toggle state and click sync: portable
  backend now propagates `checkable`/`checked` to accessibility flags and
  `linux_accessibility.inc` maps them to AT-SPI `CHECKABLE` (41)/`CHECKED` (4)
  states plus `StateChanged` (`checkable`/`checked`) events. AT-SPI button
  `DoAction(0)` now goes through `gui_core_widget_activate`, toggling the
  checkable state and resyncing the provider on Linux/macOS. The Linux fixture
  adds an initially-checked `Option` button; the external probe verifies
  `ATSPI_TOGGLE role=button name=Option checkable=1 checked=1->0 action=click`
  and the gate verifies `gui_widget_is_checked` becomes false:
  `PASS: native AT-SPI toggle click syncs gui_core checked state`. Evidence:
  `linux-sprout-accessibility: ok`, `linux-sprout-gui: ok`,
  `linux-sprout-ime: ok`, `linux-sprout-orca: ok`,
  `linux-sprout-wayland: ok`; macOS revalidated on both hosts
  (`macos-sprout-gui: ok`, `macos-sprout-accessibility: ok`,
  `macos-sprout-ime: ok` on `macmini` and `macbook`).
- 2026-12-20: Windows UIA `ILegacyIAccessibleProvider` on all main and item
  providers: exposes `UIA_LegacyIAccessiblePatternId` and
  `UIA_IsLegacyIAccessiblePatternAvailablePropertyId=true` with MSAA
  name/value/description/role/state/help/default-action mappings,
  `SetValue`/`Select`/`GetSelection` and `DoDefaultAction` (invokes buttons,
  selects list/tab items). The external UIA probe validates button `Press`
  properties, edit role/value plus `SetValue` mutation/restore, and `gamma.rs`
  list-item role/selectable/`Select` with default-action selection. Evidence
  on interactive Windows:
  `PASS: external IUIAutomation LegacyIAccessiblePattern properties and default action`,
  `windows-sprout-accessibility: ok` (`EXIT=0`); `windows-sprout-ime: ok`
  (`EXIT=0`); `windows-sprout-gui: ok` (`EXIT=0`).
- 2026-12-20: Windows UIA `IItemContainerProvider` on list/tab containers:
  providers expose `UIA_ItemContainerPatternId` and
  `UIA_IsItemContainerPatternAvailablePropertyId=true`, with
  `FindItemByProperty` supporting next-item lookup (`propertyId=0`) and
  property matching (`Name`, `SelectionItemIsSelected`, `PositionInSet`,
  `ControlType` via the item property provider). The external UIA client probe
  resolves `beta.md` by name (position 2), advances to `gamma.rs`, finds a
  selected item and verifies a missing name returns no element. Evidence on
  interactive Windows:
  `PASS: external IUIAutomation ItemContainerPattern FindItemByProperty`,
  `windows-sprout-accessibility: ok` (`EXIT=0`), and
  `windows-sprout-gui: ok` (`EXIT=0`).
- 2026-12-20: Native TSF candidate-window fixture: `sprout_win32.c` now
  implements `ITfUIElement`/`ITfCandidateListUIElement` and registers it via
  `ITfUIElementMgr::BeginUIElement`, observes Begin/Update/End through an
  `ITfUIElementSink`, and shows a real popup candidate window anchored to the
  RichEdit caret (`EM_EXGETSEL`/`EM_POSFROMCHAR` + `ClientToScreen`). The
  fixture validates candidate count/strings/page index/selection/document
  manager/updated flags through `GetUIElement` and `ITfCandidateListUIElement`,
  updates selection with `UpdateUIElement`, commits the selected candidate
  (`蚊` for candidate index 2) through the native TSF composition, and
  hides/unregisters the window on end/cancel. `gui_test_ime_candidate_commit`
  drives the candidate scenario from `windows-ime`; the UIA TextEdit probe
  also runs with the candidate window active. Evidence on interactive Windows:
  `PASS: native Windows TSF candidate window and ITfCandidateListUIElement`,
  `PASS: external IUIAutomation TextEditPattern native TSF candidate window`,
  `windows-sprout-ime: ok` (`EXIT=0`),
  `windows-sprout-accessibility: ok` (`EXIT=0`), and
  `windows-sprout-gui: ok` (`EXIT=0`). Limit: production installed TSF IME
  engines remain outside the fixture; the fixture covers the native
  candidate-window/UI-element contract and caret positioning/commit.
- 2026-12-20: Native RichEdit TSF composition: RichEdit widgets now enable
  `SES_USECTF` and `EM_SETCTFOPENSTATUS` at creation, and a focused RichEdit's
  `ITfContext` is observed through an `ITfTextEditSink`. Each write session
  enumerates `ITfContextComposition`/`ITfCompositionView` ranges and reads
  their text and `ITfRangeACP::GetExtent` offsets to update the UIA
  `ITextEditProvider` active/conversion ranges and raise
  `Composition`/`CompositionFinalized`/`ConversionTargetChanged` events without
  manually mutating the document. The legacy `WM_IME_*` handler remains only
  for non-RichEdit text controls. The accessibility probe drives native TSF
  composition `ka` through `ITfInsertAtSelection`/`StartComposition`/
  `ITfRange::SetText` and finalizes to `か` with `EndComposition`; `windows-ime`
  verifies the native document transitions `>` -> `>あ` -> `>あx` ->
  `>あxかな` -> `>あx`. Evidence on interactive Windows:
  `PASS: external IUIAutomation TextEditPattern native TSF composition and events`,
  `PASS: native Windows TSF RichEdit composition pre-edit/commit/cancel`,
  `windows-sprout-accessibility: ok` (`EXIT=0`), `windows-sprout-ime: ok`
  (`EXIT=0`), and `windows-sprout-gui: ok` (`EXIT=0`). Limit: a production
  installed TSF IME engine and its OS candidate window remain outside the
  fixture.
- 2026-12-20: Windows UIA TextPattern typography attributes:
  `GetAttributeValue` now serves `UIA_TextFlowDirectionsAttributeId`
  (`FlowDirections_Default=0`, or RightToLeft when `WS_EX_LAYOUTRTL`),
  `UIA_HorizontalTextAlignmentAttributeId` (`Left=0`/`Center=1`/`Right=2` from
  `ES_CENTER`/`ES_RIGHT`), `UIA_CapStyleAttributeId` (`CapStyle_None=0`),
  `UIA_StyleNameAttributeId` (empty BSTR) and `UIA_StyleIdAttributeId=0`. The
  style probe verifies all five on the document range and reports them in the
  UIA_ATTR_RUN summary. Evidence on interactive Windows:
  `PASS: external IUIAutomation text flow/alignment/cap/style attributes`,
  `windows-sprout-accessibility: ok` (`EXIT=0`); `windows-gui` remains
  `windows-sprout-gui: ok` (`EXIT=0`).
- 2026-12-20: Windows UIA `AriaRole`/`AriaProperties`: main providers map
  control roles (`textbox`, `button`, `listbox`, `tablist`, `status`,
  `separator`; empty for native labels) and item providers map `option`/`tab`;
  `AriaProperties` emits stable semicolon-separated name=value pairs
  (`checked`, `disabled`, `live`, `multiselectable`, `readonly` and `selected`
  where applicable). The external probe checks roles/properties on notes,
  button/toggle, list/tabs, items, status, splitter and label. Evidence on
  interactive Windows:
  `PASS: external IUIAutomation AriaRole/AriaProperties attributes`,
  `windows-sprout-accessibility: ok` (`EXIT=0`); `windows-gui` remains
  `windows-sprout-gui: ok` (`EXIT=0`).
- 2026-12-20: Windows UIA `ControllerFor` array: `gui_core` now stores
  `controller_for` via `gui_core_widget_set_controller_for` /
  `gui_core_widget_controller_for`, exposed as public
  `gui_widget_set_controller_for(widget, target_widget)` across Windows and
  portable backends (invalid/self relations rejected). Windows syncs it through
  `win32_widget_set_controller_for` and returns a one-element
  `VT_ARRAY|VT_UNKNOWN` provider SAFEARRAY for `UIA_ControllerForPropertyId`
  (client `IUIAutomationElementArray`). The gate links `Option` -> status and
  the probe checks `ControllerFor` resolves to `Ready status`/`SeedUIAStatus`.
  Evidence on interactive Windows:
  `PASS: external IUIAutomation ControllerFor element array`,
  `windows-sprout-accessibility: ok` (`EXIT=0`); `windows-gui` remains
  `windows-sprout-gui: ok` (`EXIT=0`). Linux GUI regression after core/portable
  updates remained `linux-sprout-gui: ok`.
- 2026-12-20: Windows UIA `FlowsTo`/`FlowsFrom` arrays: `gui_core` now stores
  `flows_to` via `gui_core_widget_set_flows_to` / `gui_core_widget_flows_to`,
  exposed as public `gui_widget_set_flows_to(widget, target_widget)` across
  Windows and portable backends (invalid/self relations rejected). Windows
  syncs it through `win32_widget_set_flows_to`, returns a one-element
  `VT_ARRAY|VT_UNKNOWN` provider SAFEARRAY for `UIA_FlowsToPropertyId`, and
  derives `UIA_FlowsFromPropertyId` by scanning providers whose `flows_to`
  points at the queried element (client receives
  `IUIAutomationElementArray`). The gate links `Notes field` -> `Notes` and the
  probe checks both directions:
  `PASS: external IUIAutomation FlowsTo/FlowsFrom element arrays`. Evidence on
  interactive Windows: `windows-sprout-accessibility: ok` (`EXIT=0`);
  `windows-gui` remains `windows-sprout-gui: ok` (`EXIT=0`). Linux GUI
  regression after core/portable updates remained `linux-sprout-gui: ok`.
- 2026-12-20: Windows UIA metadata properties: main and item providers now
  return `UIA_ProviderDescriptionPropertyId` containing `Seed Win32 UIA
  provider` within UIA core's composite proxy description,
  `UIA_IsPeripheralPropertyId` (true for status widgets, false for normal
  widgets/items) and `UIA_OptimizeForVisualContentPropertyId=false`. The
  external probe verifies the substring in `ProviderDescription` (because UIA
  wraps it with its HWND/non-client proxy text) and checks `IsPeripheral`/
  `OptimizeForVisualContent` on notes, status and list item providers. Evidence
  on interactive Windows:
  `PASS: external IUIAutomation ProviderDescription/IsPeripheral/visual metadata`,
  `windows-sprout-accessibility: ok` (`EXIT=0`); `windows-gui` remains
  `windows-sprout-gui: ok` (`EXIT=0`).
- 2026-12-20: Windows UIA `DescribedBy` element array: `gui_core` now stores
  `described_by` via `gui_core_widget_set_described_by` and
  `gui_core_widget_described_by`, exposed as public
  `gui_widget_set_described_by(widget, description_widget)` across Windows and
  portable backends (invalid/self/foreign-label relations rejected). Windows
  syncs it through `win32_widget_set_described_by` and returns a
  `VT_ARRAY|VT_UNKNOWN` one-element provider SAFEARRAY for
  `UIA_DescribedByPropertyId` (client `IUIAutomationElementArray`). The gate
  adds a `Notes help` label, verifies its provider identity and checks the
  client array entry; it also moved the initial `FullDescription` check before
  triggering the help-ready file to remove a timing race. Evidence on
  interactive Windows:
  `PASS: external IUIAutomation DescribedBy and description provider attributes`,
  `windows-sprout-accessibility: ok` (`EXIT=0`); `windows-gui` remains
  `windows-sprout-gui: ok` (`EXIT=0`).
- 2026-12-20: Windows UIA `FullDescription` property/event:
  `UIA_FullDescriptionPropertyId` now mirrors the widget tooltip alongside
  `UIA_HelpTextPropertyId`, and `win32_widget_set_tooltip` raises
  property-changed events for both properties when the text changes. The
  external probe verifies initial `FullDescription=Scratch notes`, subscribes to
  both properties, triggers `uia-help-event` and requires both sender events.
  Evidence on interactive Windows:
  `PASS: external IUIAutomation FullDescription property and property changed event`,
  `windows-sprout-accessibility: ok` (`EXIT=0`); `windows-gui` remains
  `windows-sprout-gui: ok` (`EXIT=0`).
- 2026-12-20: Windows UIA live status provider and `LiveRegionChanged` event:
  status widgets (`kind=7`) now attach a UIA StatusBar provider
  (`UIA_StatusBarControlTypeId`, `AutomationId=SeedUIAStatus`,
  `ClassName=Status`, localized `status`, `UIA_LiveSettingPropertyId=Polite`,
  no InvokePattern, non-focusable); `WM_SETTEXT` raises
  `UIA_LiveRegionChangedEventId` when the status text changes. The external
  probe finds `Ready status`, checks the provider attributes, registers a
  LiveRegionChanged handler, updates and restores the text through
  target-process ready hooks and verifies the sender name and restored name.
  Evidence on interactive Windows:
  `PASS: external IUIAutomation live status provider and LiveRegionChanged event`,
  `windows-sprout-accessibility: ok` (`EXIT=0`); `windows-gui` remains
  `windows-sprout-gui: ok` (`EXIT=0`).
- 2026-12-20: Windows UIA form-state properties and events: `gui_core` now
  stores `form_required`/`form_valid` via
  `gui_core_widget_set_form_state` with `gui_core_widget_form_required`/
  `gui_core_widget_form_valid`, exposed as public
  `gui_widget_set_form_state(widget, required, data_valid)` and synced on
  Windows through `win32_widget_set_form_state`. Providers return the mutable
  values for `UIA_IsRequiredForFormPropertyId`/`UIA_IsDataValidForFormPropertyId`
  and raise property-changed On/Off events when changed. The external probe
  registers both properties on `Notes`, toggles On/On then Off/Off via
  ready-file target hooks and checks events plus property bools. Evidence on
  interactive Windows:
  `PASS: external IUIAutomation IsRequiredForForm/IsDataValidForForm property changed events`,
  `windows-sprout-accessibility: ok` (`EXIT=0`); `windows-gui` remains
  `windows-sprout-gui: ok` (`EXIT=0`).
- 2026-12-20: Windows UIA LabeledBy and static label providers: `gui_core` now
  stores `widget.labeled_by` via `gui_core_widget_set_labeled_by` /
  `gui_core_widget_labeled_by`, exposed as public
  `gui_widget_set_labeled_by(widget, label_widget)` across Windows and portable
  backends (invalid/self/foreign-label relations rejected). The Win32 backend
  syncs the relation through `win32_widget_set_labeled_by`; static label widgets
  (`kind=1`) now attach a UIA Text provider (`UIA_TextControlTypeId`,
  `AutomationId=SeedUIALabel`, class/localized type `Label`/`label`, no
  InvokePattern, non-focusable), and `UIA_LabeledByPropertyId` returns the label
  provider. The external selection probe resolves the `Notes field` label
  element, checks its attributes/invoke rejection, and verifies the `Notes`
  edit `LabeledBy` points to it. Evidence on interactive Windows:
  `PASS: external IUIAutomation LabeledBy and label provider attributes`,
  `windows-sprout-accessibility: ok` (`EXIT=0`); `windows-gui` remains
  `windows-sprout-gui: ok` (`EXIT=0`).
- 2026-12-20: Linux x86-64 GUI/accessibility/IME regression revalidation on the
  local X11 stack: `gui_gates gui` passed (`linux-sprout-gui: ok`, including
  per-run font pixels, dynamic line height, clipboard and resize checks),
  `gui_gates accessibility` passed AT-SPI actions/list selection/select-all/
  layout attributes/text runs (`linux-sprout-accessibility: ok`, `EXIT=0`),
  `gui_gates ime` passed the IBus engine pre-edit/commit/cancel flow
  (`linux-sprout-ime: ok`, `EXIT=0`), and `gui_gates orca` passed a real Orca
  speech/output control session (`linux-sprout-orca: ok`, `EXIT=0`). Later
  revalidation (above) ran headless Wayland and reached `macbook`; external
  AXObserver/VoiceOver remains blocked by macOS TCC and full RichEdit/TSF
  native composition/candidate UI remains open.
- 2026-12-20: Windows UIA TextEditPattern IMM32 message tracking: the `win32`
  text subclass handles `WM_IME_STARTCOMPOSITION`, `WM_IME_COMPOSITION`
  (`GCS_COMPSTR` and `GCS_RESULTSTR` read via `ImmGetCompositionStringW`) and
  `WM_IME_ENDCOMPOSITION`, replacing the tracked document range with the
  composition/result text, updating active/conversion ranges and raising UIA
  `Composition`/`CompositionFinalized`/conversion events; `WM_SETTEXT` clears
  composition state, inactive result messages are ignored and an empty
  synthetic result falls back to the current composition string. The external
  probe drives real IMM32 messages: the target hook sets the HIMC string with
  `ImmSetCompositionStringW`, pumps the queued composition update, then sends
  `GCS_RESULTSTR` and `WM_IME_ENDCOMPOSITION`. Evidence on interactive
  Windows: `PASS: external IUIAutomation TextEditPattern composition and events`,
  `windows-sprout-accessibility: ok` (`EXIT=0`); `windows-gui` remains
  `windows-sprout-gui: ok` (`EXIT=0`). Limit: the handler owns document text
  mutation instead of forwarding to RichEdit native candidate/styling; full
  TSF services/candidate UI remain open. Superseded for RichEdit by the native
  TSF composition entry above (the legacy handler remains only for
  non-RichEdit controls).
- 2026-12-20: Windows UIA TextEditPattern composition provider/events: text
  edits now implement `ITextEditProvider`, advertise
  `UIA_IsTextEditPatternAvailablePropertyId`/`UIA_TextEditPatternId`, return
  `GetActiveComposition`/`GetConversionTarget` ranges while composing (NULL
  otherwise), and raise `UIA_TextEdit_TextChangedEventId` for
  `Composition`/`CompositionFinalized` and
  `UIA_TextEdit_ConversionTargetChangedEventId`. The external
  `CUIAutomation8`/`IUIAutomation3` probe registers TextEdit and conversion
  handlers, observes `ka` active/conversion ranges, finalizes to `か`, verifies
  finalized document/event and cleared NULL ranges. Evidence on interactive
  Windows: `PASS: external IUIAutomation TextEditPattern composition and events`,
  `windows-sprout-accessibility: ok` (`EXIT=0`); `windows-gui` remains
  `windows-sprout-gui: ok` (`EXIT=0`). Subsequently wired to real IMM32
  `WM_IME_*` messages in the entry above. The macOS arm64 `macmini`
  `portable_gate` font-width flake is fixed in the
  Fixed section above.
- 2026-12-20: Windows UIA ValueIsReadOnly property-changed event: providers
  cache `last_readonly` (initialized from `ES_READONLY` and refreshed by the
  getter); the shared subclass handles `EM_SETREADONLY`, reads the resulting
  style and raises `UIA_ValueIsReadOnlyPropertyId` property-changed with
  On/Off booleans. The external probe registers on the Notes edit, sends
  `EM_SETREADONLY` TRUE then FALSE and verifies both events and property
  values. Evidence on interactive Windows:
  `PASS: external IUIAutomation ValueIsReadOnly property changed events (On/Off)`,
  `windows-sprout-accessibility: ok` (`EXIT=0`); `windows-gui` remains
  `windows-sprout-gui: ok` (`EXIT=0`).
- 2026-12-20: Windows UIA TextPattern RangeFromChild validation:
  `ITextProvider::RangeFromChild` now checks that a non-null child belongs to
  the text provider (pointer match or `UIA_AutomationIdPropertyId ==
  SeedUIAEdit`) and rejects foreign elements with `E_INVALIDARG`/no range;
  valid children return the full document range since RichEdit exposes no
  child elements. The range probe verifies the edit element returns the full
  fixture text and a parent-window element is rejected. Evidence on
  interactive Windows:
  `PASS: external IUIAutomation TextPattern RangeFromChild validation`,
  `windows-sprout-accessibility: ok` (`EXIT=0`); `windows-gui` remains
  `windows-sprout-gui: ok` (`EXIT=0`).
- 2026-12-20: Windows UIA TextPattern visible viewport ranges:
  `ITextProvider::GetVisibleRanges` now computes the visible RichEdit range
  from `EM_GETFIRSTVISIBLELINE`, `EM_GETLINECOUNT`, per-line `EM_LINEINDEX`
  and `EM_POSFROMCHAR` against the client height instead of returning the
  entire document (plain edits keep the fallback). The range probe sets a
  40-line document and verifies one non-empty visible range contains
  `line 0`, excludes `line 39` and is shorter than the full text. Evidence on
  interactive Windows:
  `PASS: external IUIAutomation TextPattern visible ranges viewport`,
  `windows-sprout-accessibility: ok` (`EXIT=0`); `windows-gui` remains
  `windows-sprout-gui: ok` (`EXIT=0`).
- 2026-12-20: Windows UIA TextPattern RangeFromPoint hit testing:
  `ITextProvider::RangeFromPoint` now converts the UIA screen point through
  `ScreenToClient`, calls RichEdit/Edit `EM_CHARFROMPOS`, clamps the character
  index to text length and returns a degenerate range; previously it returned
  the entire document range. The range probe takes the center of the `alpha`
  range bounding rectangle, calls `RangeFromPoint`, verifies the returned
  range text is empty, expands to `TextUnit_Character` and confirms the
  resulting character belongs to `alpha`. Evidence on interactive Windows:
  `PASS: external IUIAutomation TextPattern RangeFromPoint hit test`,
  `windows-sprout-accessibility: ok` (`EXIT=0`); `windows-gui` remains
  `windows-sprout-gui: ok` (`EXIT=0`).
- 2026-12-20: Windows UIA native edit TextSelectionChanged event: text
  providers cache `last_sel_start`/`last_sel_end` (initialized at attach and
  refreshed in `seed_uia_set_selection`); the shared subclass re-reads native
  selection after `WM_CHAR`/paste/cut/clear/undo/key/mouse/focus messages and
  raises `UIA_Text_TextSelectionChangedEventId` when the selection changes.
  `win32_uia_client_native_edit_probe` now also registers a selection-changed
  handler around its native `WM_CHAR`, requiring TextChanged, ValueChanged
  and TextSelectionChanged together. Evidence on interactive Windows:
  `PASS: external IUIAutomation native edit TextSelectionChanged event`,
  `windows-sprout-accessibility: ok` (`EXIT=0`); `windows-gui` remains
  `windows-sprout-gui: ok` (`EXIT=0`).
- 2026-12-20: Windows UIA additional common/item properties:
  main providers now serve `UIA_OrientationPropertyId` (Vertical for list,
  Horizontal for tabs, splitter axis, None otherwise),
  `UIA_ItemTypePropertyId` (`List`/`Tabs`/`Splitter`/`Edit`/`Button`),
  empty `UIA_ItemStatusPropertyId`, and false
  `UIA_IsDataValidForFormPropertyId`; item providers serve Orientation
  (Vertical list/Horizontal tabs), ItemType (`ListItem`/`TabItem`),
  ItemStatus (`selected`/`unselected` based on current selection) and false
  IsDataValidForForm. The external probe verifies these on list/tabs and
  selected/unselected `alpha`/`beta` items. Evidence on interactive Windows:
  `PASS: external IUIAutomation Orientation/ItemType/ItemStatus/IsDataValidForForm attributes`,
  `windows-sprout-accessibility: ok` (`EXIT=0`); `windows-gui` remains
  `windows-sprout-gui: ok` (`EXIT=0`).
- 2026-12-20: Windows UIA TextPattern range bounding rectangle geometry:
  `ITextRangeProvider::GetBoundingRectangles` now walks RichEdit lines via
  `EM_EXLINEFROMCHAR`/`EM_LINEINDEX`/`EM_LINELENGTH`, measures each segment
  with `EM_POSFROMCHAR` converted through `ClientToScreen`, uses the control
  font line height and emits `VT_R8` quadruples `(left, top, width, height)`
  per line segment (minimum 1 px width; non-RichEdit controls retain the
  window-rect fallback). Range probe fetches the restored `alpha` range
  rectangles and verifies positive width/height, containment inside the edit
  window and width <80% of the edit width instead of the old whole-window
  rect. Evidence on interactive Windows:
  `PASS: external IUIAutomation TextPattern bounding rectangles geometry`,
  `windows-sprout-accessibility: ok` (`EXIT=0`); `windows-gui` remains
  `windows-sprout-gui: ok` (`EXIT=0`).
- 2026-12-20: Windows UIA HasKeyboardFocus property-changed events and cached
  focus state: providers now cache `last_has_focus` at attach and update it
  from native `WM_SETFOCUS`/`WM_KILLFOCUS`, serving
  `UIA_HasKeyboardFocusPropertyId` from that cache so UIA callback threads do
  not depend on thread-local `GetFocus`; the shared subclass raises
  property-changed On/Off events, and item providers derive their
  HasKeyboardFocus from the container cache plus selected item state. The
  external probe registers a handler on the password edit, calls UIA
  `SetFocus`, observes On/true, then focuses `Option` and observes Off/false
  plus `Option` true. Evidence on interactive Windows:
  `PASS: external IUIAutomation HasKeyboardFocus property changed events (On/Off)`,
  `windows-sprout-accessibility: ok` (`EXIT=0`); `windows-gui` remains
  `windows-sprout-gui: ok` (`EXIT=0`).
- 2026-12-20: Windows UIA IsOffscreen ShowWindow property-changed event:
  providers cache `last_offscreen` (initialized at attach and refreshed by the
  IsOffscreen getter); `button_uia_subclass_proc` handles `WM_SHOWWINDOW`
  using the transition signalled by `wParam` through
  `seed_uia_window_offscreen_state` (message precedes visibility style
  change) and raises `UIA_IsOffscreenPropertyId` property-changed with
  old/new booleans. The external selection probe registers a property handler
  on the hidden button, calls `ShowWindow(hidden_hwnd, SW_SHOW)`, waits for
  Offscreen->Onscreen (false), then `SW_HIDE` and waits for
  Onscreen->Offscreen (true). Evidence on interactive Windows:
  `PASS: external IUIAutomation IsOffscreen property changed event on ShowWindow`,
  `windows-sprout-accessibility: ok` (`EXIT=0`); `windows-gui` remains
  `windows-sprout-gui: ok` (`EXIT=0`).
- 2026-12-20: RichEdit arbitrary-range multi-edit: `seed_uia_multi_caret_edit`
  now accepts any 2-4 non-overlapping provider selections:
  `WM_CHAR`/`WM_IME_CHAR`/`WM_PASTE` replace each selection range (or insert
  at degenerate carets) descending and collapse to carets with cumulative
  shift; Backspace/Delete remove selected ranges (or adjacent chars at
  carets) through sorted/merged deletion intervals and translate/dedupe
  survivor positions; `seed_uia_sync_multiselection_highlight` clears stale
  range highlights after collapse. Undo/redo stacks now store full
  `SeedUiaSelection` ranges (start/end) instead of caret positions and restore
  range selections plus styles/native selection; undo/redo interception uses
  `seed_uia_multi_edit_active`. Range probe selects `alpha`+`beta` as two
  ranges, types `Z` (`Z Z...`, 2 carets), verifies undo restores both ranges,
  redo restores carets, undo again, Backspace removes both ranges
  (` \r\n...`, 2 carets) and undo restores both ranges. Evidence on
  interactive Windows: `PASS: external IUIAutomation multi-range
  replace/remove`, `windows-sprout-accessibility: ok` (`EXIT=0`);
  `windows-gui` remains `windows-sprout-gui: ok` (`EXIT=0`). Limits: edits
  collapse ranges to carets; 8 snapshots/64 KiB cap.
- 2026-12-20: RichEdit multi-caret redo: added an 8-level redo snapshot stack
  parallel to undo (text <=65,535 UTF-16 units plus caret positions). Every
  multi-caret batch clears redo and records its result; undo pushes the
  replaced text/positions to redo, and `EM_REDO` while multi-caret is active
  restores the redone text via non-undoable `EM_REPLACESEL`, reapplies
  provider styles/caret positions, pushes current state back to undo and
  emits one `ValueChanged`/`TextChanged` pair. Selection/native-input/
  `WM_SETTEXT`/destroy clear both stacks. Range probe verifies `EM_REDO`
  restores `~alpha beta~...` with 2 carets after undo, then `WM_UNDO`
  restores the original. Evidence on interactive Windows:
  `PASS: external IUIAutomation multi-caret redo`,
  `windows-sprout-accessibility: ok` (`EXIT=0`); `windows-gui` remains
  `windows-sprout-gui: ok` (`EXIT=0`). Limits: 8 snapshots and 64 KiB text
  cap; arbitrary range edits still use single native selection.
- 2026-12-20: RichEdit multi-caret batch undo: each multi-caret batch pushes
  old text (<=65,535 UTF-16 units) and caret positions onto an 8-level
  provider stack; `WM_UNDO`/`EM_UNDO` while multi-caret is active pops the
  batch, restores the document text with non-undoable `EM_REPLACESEL`,
  reapplies provider `GuiTextStyle` runs, restores provider/native caret
  positions and raises one `ValueChanged`/`TextChanged` pair. Inner
  multi-caret edits use non-undoable `EM_REPLACESEL` so RichEdit's native undo
  queue is not polluted; selection changes, native input, `WM_SETTEXT` and
  destroy clear the multi-caret undo stack. Range probe now verifies `WM_UNDO`
  after multi-caret paste restores `alpha beta...` with 2 carets, and after a
  typed `~` restores the original text/carets. Evidence on interactive
  Windows: `PASS: external IUIAutomation multi-caret undo`,
  `windows-sprout-accessibility: ok` (`EXIT=0`); `windows-gui` remains
  `windows-sprout-gui: ok` (`EXIT=0`). Limits: 8 snapshots and 64 KiB text
  cap; redo is not multi-caret aware.
- 2026-12-20: RichEdit multi-caret paste and IME commit: multi-caret editing
  now also handles `WM_IME_CHAR` and `WM_PASTE` (reads bounded 65535-unit
  CF_UNICODETEXT and inserts at every degenerate caret descending, updating
  caret positions) while `WM_CUT` is consumed as a no-op for degenerate
  carets. The range probe now sends IME `@` and restores with Backspace, then
  snapshots the clipboard (new probe-owned hidden window owner), sets `XY`,
  sends `WM_PASTE`, verifies `XYalpha betaXY...` and two carets, deletes with
  two `VK_BACK` presses, restores the prior clipboard and fixes
  `restore_clipboard` to return 0 when `OpenClipboard` fails instead of
  masquerading as success. Evidence on interactive Windows:
  `PASS: external IUIAutomation multi-caret paste/IME`,
  `windows-sprout-accessibility: ok` (`EXIT=0`); `windows-gui` remains
  `windows-sprout-gui: ok` (`EXIT=0`). Limits: multi-caret undo/arbitrary
  range edits still use single native selection; paste bounded to 65535
  UTF-16 units.
- 2026-12-20: RichEdit independent multi-caret rendering and editing:
  `ITextRangeProvider::AddToSelection` adds distinct degenerate carets (up to
  4 sorted) when all current selections are degenerate, and
  `RemoveFromSelection` removes matching carets; `button_uia_subclass_proc`
  intercepts printable `WM_CHAR`, `VK_BACK` and `VK_DELETE` when multiple
  degenerate carets are active, edits every caret in descending order,
  updates/dedupes provider caret positions, and raises one
  `ValueChanged`/`TextChanged` pair per batch. Secondary carets are painted in
  `WM_PAINT`/`WM_PRINTCLIENT`/`WM_PRINT` via `EM_POSFROMCHAR` while the native
  RichEdit caret remains primary. Smoke adds a `CARET` pixel check and range
  probe adds real typed `WM_CHAR '~'`/`VK_BACK` verification. Evidence on
  interactive Windows:
  `PASS: native RichEdit secondary multi-caret rendered`,
  `PASS: external IUIAutomation multi-caret add/type/backspace`,
  `windows-sprout-gui: ok` (`EXIT=0`), `windows-sprout-accessibility: ok`
  (`EXIT=0`). Limits: editing covers printable chars/Backspace/Delete over
  degenerate carets; paste/cut/undo/IME and arbitrary range edits still use the
  single native selection and clear multi-caret state.
- 2026-12-20: Windows UIA native edit TextChanged/ValueChanged events:
  `button_uia_subclass_proc` now captures pre-edit text length/text for
  `WM_CHAR`, `WM_PASTE`, `WM_CUT`, `WM_CLEAR`, `WM_UNDO`, `WM_SETTEXT`,
  `EM_REPLACESEL`, `WM_IME_CHAR` and Backspace/Delete on text providers,
  compares post-edit length/text, and raises `UIA_Text_TextChangedEventId` plus
  `UIA_ValueValuePropertyId` property-changed with old/new strings;
  `ValuePattern.SetValue` now relies on the same `WM_SETTEXT` subclass path
  instead of raising duplicate events. `uia_probe.sd` gains
  `win32_uia_client_native_edit_probe`, which sends a native `WM_CHAR` (`~`)
  to the Win32 edit, registers TextChanged and ValueChanged handlers, verifies
  the event value equals the resulting native text and restores the original
  text with `WM_SETTEXT`. Evidence on interactive Windows:
  `PASS: external IUIAutomation native edit TextChanged and ValueChanged events`,
  `windows-sprout-accessibility: ok` (`EXIT=0`); `windows-gui` remains
  `windows-sprout-gui: ok` (`EXIT=0`). Limits: pre/post text comparison uses
  length plus a bounded 64 KiB prefix, so same-length replacements beyond that
  prefix may not raise events.
- 2026-12-20: Windows UIA BoundingRectangle property-changed event:
  `SeedUiaButtonProvider` now stores its last window rect and the shared
  provider subclass calls `seed_uia_emit_bounds_changed` after
  `WM_WINDOWPOSCHANGED`, raising `UIA_AutomationPropertyChangedEventId` for
  `UIA_BoundingRectanglePropertyId` with `VT_ARRAY|VT_R8` old/new screen
  rectangles; the property getter also refreshes the cached rect. The
  external selection probe registers a property-changed handler on the list
  before the existing `MoveWindow +60/+40` resize test, waits for the event,
  validates the sender with `CompareElements` and checks the new bounds
  dimensions. Evidence on interactive Windows:
  `PASS: external IUIAutomation BoundingRectangle property changed event`,
  `windows-sprout-accessibility: ok` (`EXIT=0`); `windows-gui` remains
  `windows-sprout-gui: ok` (`EXIT=0`).
- 2026-12-20: RichEdit secondary multi-selection highlight: provider
  multi-selection ranges are now rendered natively by
  `seed_uia_apply_secondary_highlights`/`seed_uia_sync_multiselection_highlight`;
  secondary non-primary ranges receive `COLOR_HIGHLIGHT`/`COLOR_HIGHLIGHTTEXT`
  `CHARFORMAT2W` overrides after reapplying base and per-run
  `GuiTextStyle` formats, and the base/run colors are restored when selection
  collapses to one caret, native mouse/key/edit input resets the collection,
  or `WM_SETTEXT` replaces the text; style updates reapply highlights. The
  Windows GUI smoke (`seed_rich_edit_style_smoke`) verifies
  `PrintWindow` highlight pixels increase for a secondary range and clear
  after collapsing selection, with status 47 for failure:
  `PASS: native RichEdit secondary multi-selection highlight rendered`,
  `windows-sprout-gui: ok` (`EXIT=0`); `windows-accessibility` regression
  remains `windows-sprout-accessibility: ok` (`EXIT=0`). Limits: the Win32 edit
  still has one native caret/primary selection; independent multi-caret
  editing/rendering remains open.
- 2026-12-20: Windows UIA structure-changed events and list item removal:
  `win32_list_add`/`win32_list_remove`/`win32_list_clear` now raise
  `UIA_StructureChangedEventId` via `UiaRaiseStructureChangedEvent`:
  `StructureChangeType_ChildAdded` on the new item provider (no runtime ID),
  `StructureChangeType_ChildRemoved` on the list/tab container with the
  removed item runtime ID, and `StructureChangeType_ChildrenInvalidated` on
  clear. `win32_list_remove` now supports native LISTBOX via
  `LB_DELETESTRING` in addition to SysTabControl32 `TCM_DELETEITEM`, with
  matching backend error text. The external selection probe registers
  `IUIAutomationStructureChangedEventHandler` on list and tab containers,
  drives staged temporary item add/remove through the probe harness, and
  matches added `SeedUIAListItem`/`SeedUIATabItem` and removed
  `SeedUIAList`/`SeedUIATabs` senders. Evidence on interactive Windows:
  `PASS: external IUIAutomation StructureChanged events for list and tabs`,
  `windows-sprout-accessibility: ok` (`EXIT=0`); `windows-gui` remains
  `windows-sprout-gui: ok` (`EXIT=0`). Limits: single add/remove probed;
  clear ChildrenInvalidated not separately probed.
- 2026-12-20: Native Windows ListBox multi-selection/SelectAll and UIA
  propagation: LISTBOX is created with `LBS_EXTENDEDSEL`; native wrappers use
  `LB_SETSEL`/`LB_GETSEL`/`LB_GETSELCOUNT`/`LB_GETSELITEMS` and add
  `win32_list_select_all`/`gui_platform_win32_list_select_all`; the Windows
  backend's `backend_list_select_all` now selects every item
  (`gui_list_get_selected_index` returns first selected index 0) and
  `legacy_list_set_selected` resets to one item. UIA `SelectionPattern`
  reports `CanSelectMultiple=true` in methods and container properties,
  returns all selected items, and item Select/AddToSelection/
  RemoveFromSelection map to extended selection with selection-item events;
  the external probe requires 24 selected items after `gui_list_select_all`
  and verifies `alpha`/`beta` add/remove transitions. Windows smoke/context
  list selection was moved to `LB_SETSEL`. Evidence on interactive Windows:
  `windows-accessibility` prints `PASS: native Windows ListBox SelectAll
  multi-selection` and `windows-sprout-accessibility: ok` (`EXIT=0`);
  `windows-gui` prints `windows-sprout-gui: ok` (`EXIT=0`).
- 2026-12-20: Windows UIA standard provider properties:
  `seed_uia_get_property_value` now serves
  `UIA_BoundingRectanglePropertyId` (`VT_ARRAY|VT_R8` screen rect from
  `GetWindowRect`), `UIA_ProcessIdPropertyId`,
  `UIA_FrameworkIdPropertyId=Seed`, `UIA_LocalizedControlTypePropertyId`
  (`button`/`edit`/`list`/`tab`/`splitter`), and false
  `UIA_IsDialogPropertyId`/`UIA_IsRequiredForFormPropertyId`. The external
  selection probe compares list and Password bounding rectangles to native
  window rects and verifies process id, framework id, localized type, dialog
  and form flags. Evidence: `windows-sprout-accessibility: ok` on the
  interactive Windows desktop (`EXIT=0`).
- 2026-12-20: Windows UIA selection-container properties:
  `seed_uia_get_property_value` now serves
  `UIA_SelectionCanSelectMultiplePropertyId` (false) and
  `UIA_SelectionIsSelectionRequiredPropertyId` (false for LISTBOX, true for
  SysTabControl32 tabs) for selection providers, and the external
  `win32_uia_client_selection_probe` checks both through
  `GetCurrentPropertyValue` alongside the existing SelectionPattern methods.
  Evidence: `windows-sprout-accessibility` external selection probe and
  `windows-sprout-accessibility: ok` on the interactive Windows desktop.
- 2026-12-20: Shared list multi-selection and `SelectAll` on portable
  Linux/macOS: `GuiWidget` now carries `selected_items: List[int]`; single
  `gui_list_set_selected`/arrow navigation reset to one index, public
  `gui_list_select_all`/`gui_core_list_select_all` selects every item, and
  `gui_core_list_clear_selection` clears the whole set. Portable sync sends
  comma-separated selected indices; Linux AT-SPI parses them into an item
  selection mask, exposes all selected children, and implements
  `Selection.SelectAll` via kind-13 op 3; macOS parses them into an
  `NSIndexSet` and returns every selected virtual item from
  `accessibilitySelectedChildren`. Gates: `gui_core_test.sd` (`ok`), Linux
  probe marker `ATSPI_LIST_SELECT_ALL count=3
  names=alpha.txt,beta.md,gamma.rs restore=alpha.txt`,
  `linux-sprout-accessibility: ok`; macOS marker `PASS: native NSAccessibility
  list SelectAll multi-selection`, `macos-sprout-accessibility: ok`; Linux
  `gui` remains `linux-sprout-gui: ok`. Windows legacy ListBox backend was
  still single-select at this point; native extended multi-selection followed
  in the 2026-12-20 Windows ListBox entry above.
- 2026-12-20: Dynamic per-run background height for styled portable text on
  Linux X11/Wayland and macOS: background rectangles now use
  `max(line_height, layout_size + 2)` instead of being capped at 16 px, so a
  size-24 line with background paints 24+ rows. `portable_gate.sd` styles the
  large line with a yellow background plus a trailing styled space and
  asserts at least 20 yellow pixels in the background column
  (`PASS: dynamic styled line height pixels`); gates:
  `linux-sprout-gui: ok`, `linux-sprout-wayland: ok`, `macos-sprout-gui: ok`.
- 2026-12-20: macOS styled NSAccessibility bounds and dynamic line heights:
  SGView now builds styled attributed ranges with real effective run fonts
  (`sgStyledAttributedStringForRange:`), computes per-line heights
  (`sgLineHeightForRange:`, respecting 2/3 super/subscript sizing), measures
  prefix/segment widths in `accessibilityBoundsForRange:` with those runs, and
  routes `accessibilityRangeForPosition:` through styled `sgHitInLine:` with
  dynamic line-height bands. The accessibility fixture adds `BigLine`
  (`A\nB`, Menlo 24 on first line) and snapshot prints `axstyled label=BigLine
  range=0,1 ... width_ok=1 height=24.0`; gates output
  `PASS: native NSAccessibility styled bounds and dynamic line height` and
  `macos-sprout-accessibility: ok` on `macos-arm64`. Existing multiline
  line/range/scroll/position checks remain green. Limits: AX still uses a
  single caret range and no horizontal scrolling.
- 2026-12-20: macOS virtual list-item AXPress activation: enabled
  `SGAXListItem` elements advertise `NSAccessibilityPressAction`;
  `accessibilityPerformPress` queues a kind-14 platform event for parent
  list/item index; `sgp_next_event` delivers it, portable selects the item,
  posts `GUI_EVENT_LIST_ACTIVATE` and resyncs AX notifications/snapshot.
  `sgp_test_ax_press` now searches both SGViews and virtual list items
  through `accessibilityChildren`. The gate presses `gamma.rs`, pumps event 2
  targeting the list, and verifies
  `axlist label=Files rows=4 selected=2 selected_label=gamma.rs children=4
  selected_count=1`:
  `PASS: native NSAccessibility list item AXPress activation` and
  `macos-sprout-accessibility: ok` on `macos-arm64`. Limits: `SelectAll`
  remains false for the single-select model.
- 2026-12-20: Linux list-item activation and keyboard Enter activation:
  virtual AT-SPI list items now advertise Action `activate` (disabled
  parents expose no action); `DoAction(0)` queues kind 14, which the portable
  backend applies via `gui_core_list_set_selected`, posts
  `GUI_EVENT_LIST_ACTIVATE` (and selection event when changed) and resyncs
  accessibility. Focused list/tab widgets handle Return (key 13) by posting
  `GUI_EVENT_LIST_ACTIVATE` for the selected item. `atspi_probe.sd` checks
  gamma item action/DoAction/selection/restore
  (`ATSPI_LIST_ACTIVATION item=gamma.rs action=activate selected=gamma.rs
  restore=alpha.txt`); the Orca gate sends real Return after Down, fixture
  receives event 2 and prints `ORCA_ACTIVATED_BETA`, summary now
  `ORCA_SESSION_OK title=1 button=1 notes=1 text=1 list=1 item=beta.md
  activate=1`. Evidence on Linux `linux-x86_64`:
  `linux-sprout-accessibility: ok`, `linux-sprout-orca: ok`. Limits:
  SelectAll still returns false (single-select model); macOS virtual list
  items still lack AXPress.
- 2026-12-20: Dynamic styled line height in portable text widgets on Linux
  X11/Wayland and macOS: `portable_line_heights` computes each logical line as
  `max(16, largest effective style size)` (superscript/subscript use their 2/3
  scaled size), and `portable_fit_lines`/scroll-to-line/draw use cumulative
  heights so a size-24 line occupies 24 px while runs up to 16 px preserve the
  existing 16 px gate geometry. `portable_gate.sd` adds a two-line footer
  widget (size-24 red line, size-14 blue line) and verifies the blue glyph
  starts below y=27 (`PASS: dynamic styled line height pixels`):
  `linux-sprout-gui: ok`, `linux-sprout-wayland: ok`, `macos-sprout-gui: ok`;
  macOS accessibility multiline line/range/scroll expectations remain green
  (`macos-sprout-accessibility: ok`). Limits: macOS AX hit/range rectangles
  still use 12pt glyph widths and 16 px height for taller styled lines.
- 2026-12-20: Scaled super/subscript portable text runs on Linux X11/Wayland
  and macOS: super/subscript spans now select effective glyph size
  `max(8, 2/3 * size)` and shift the baseline by `-size/2` / `+size/2` px
  instead of only offsetting full-size glyphs; widths/backgrounds use the
  scaled run geometry while the per-line background height still respects the
  16 px rhythm. `portable_gate.sd` asserts the superscript block has fewer
  painted rows than the normal block (`styled superscript glyph was not scaled
  down` when not) in addition to colors/background/vertical placement. Gates:
  `linux-sprout-gui: ok`, `linux-sprout-wayland: ok`, `macos-sprout-gui: ok`.
  Limits: line height remains the fixed 16 px row model for larger styled
  fonts.
- 2026-12-20: macOS NSAccessibility virtual list/tab child elements and
  notifications: `macos.sd` now forwards `gui_platform_window_accessible_items`
  to new `sgp_window_accessible_items`; SGView parses selected index + labels
  into virtual `SGAXListItem` `NSAccessibilityElement` children (`AXRow` for
  lists, `AXRadioButton` for tabs) with label/value, parent, parent-space frame
  and selected state, and exposes `accessibilityRows`,
  `accessibilityRowCount` and `accessibilitySelectedChildren`. Item-count
  changes post `NSAccessibilityRowCountChangedNotification` and
  `NSAccessibilityLayoutChangedNotification`; selection changes post
  `NSAccessibilitySelectedChildrenChangedNotification`. The accessibility
  snapshot prints `axitem` and `axlist` rows; the gate adds `delta.txt` and
  selects `alpha.txt`, verifies notification increases and requires
  `PASS: native NSAccessibility list items, selection and row/selection
  notifications` with `macos-sprout-accessibility: ok` on `macos-arm64`.
  Also fixed macOS AX logical-line metrics for styled spans (group same-origin
  span entries) and moved offscreen text sentinels to +/-20000 within platform
  validation bounds so scrolled `Multiline` line/range/bounds/position tests
  stay green under the styled-run renderer.
- 2026-12-20: Portable per-run font family/size/weight/italic/underline/
  strikethrough rendering on Linux X11, Wayland and macOS:
  `gui_platform_text_run_width` and `gui_platform_window_text_run` pack run
  attributes into the scalar ABI and render through PangoCairo on Linux
  (`linux_text.inc`: absolute pixel size, bold >=600, italic, `monospace`/
  `sans` families, drawn decoration lines at baseline+2 and baseline-5) and
  AppKit on macOS (`NSFont` via `monospacedSystemFontOfSize:`/
  `systemFontOfSize:`/`fontWithName:size:` plus symbolic bold/italic traits,
  baseline aligned with ascender, fixed decoration rows). `portable.sd` uses
  the run APIs for styled spans and keeps the 16 px line rhythm by capping
  background height; Wayland styled runs now pass explicit text lengths so
  Pango really applies font size/weight/italic. `portable_gate.sd` verifies
  exact pixels for size 8 vs 16, normal vs bold, italic slant, monospace vs
  sans family, underline/strikethrough rows and the styled-space backgrounds,
  printing `PASS: per-run family/size/weight/italic/underline/strike pixels`
  plus the prior foreground/background/vertical marker:
  `linux-sprout-gui: ok`, `linux-sprout-wayland: ok`, `macos-sprout-gui: ok`.
  Limits: super/subscript remains baseline-shift without glyph scaling, and
  the portable row height stays fixed at 16 px for larger styles.
- 2026-12-20: Portable per-run foreground/background/vertical text rendering
  on Linux X11/Wayland and macOS: new `gui_platform_text_width` (backed by
  `sgp_text_width`/`sgpwl_text_width`/macOS `sizeWithAttributes:`) lets the
  shared `portable.sd` text draw split each logical line by `GuiTextStyle`
  UTF-8 code-point ranges (LF/CRLF offsets), fill per-run background rects,
  draw per-run foreground colors and shift `superscript`/`subscript` baselines
  by -5/+4 px; style add/clear now redraws/resyncs the widget.
  `portable_gate.sd` paints red superscript/blue normal full-block runs with
  yellow/green backgrounds plus a styled second line and verifies exact
  pixels (`PASS: per-run foreground/background/vertical text pixels`):
  `linux-sprout-gui: ok`, `linux-sprout-wayland: ok`, `macos-sprout-gui: ok`.
  Also fixed X11 key handling so modifier keysyms are not forwarded as text
  characters while arrows/Home/End/Page keys still expose their keysyms
  (clipboard Ctrl+C/V and Orca Down-key gates remain green:
  `linux-sprout-accessibility: ok`, `linux-sprout-orca: ok`). Limits: portable
  drawing covers fg/bg and baseline-shift vertical only; family/size/weight/
  italic, underline/strikethrough and full glyph-scaled vertical metrics remain
  accessibility/RTF metadata on Linux/macOS.
- 2026-12-20: Linux AT-SPI Selection mutations and real keyboard list
  navigation: `SelectChild`/`ClearSelection` queue a kind-13 platform event
  that the portable backend applies with `gui_core_list_set_selected`/
  new `gui_core_list_clear_selection`, posts `GUI_EVENT_LIST_SELECTION`, and
  syncs `StateChanged`/`SelectionChanged` back over AT-SPI (`SelectAll` stays
  false for the single-select model). X11 KeyPress now forwards special
  keysyms when `XLookupString` has no text bytes, and focused list/tab widgets
  handle Up/Down via `gui_core_list_select_next`/`_prev`. The external probe
  drives `SelectChild(1)` -> `IsChildSelected` -> `ClearSelection` ->
  `SelectChild(0)` (`ATSPI_SELECTION_MUTATION select=beta.md clear=1
  restore=alpha.txt`), `gui_core_test.sd` covers clear-selection events (`ok`),
  and the Orca gate now sends a real `xdotool key Down`; the fixture receives
  `GUI_EVENT_LIST_SELECTION` and Orca speaks `beta.md.` (`ORCA_SESSION_OK
  title=1 button=1 notes=1 text=1 list=1 item=beta.md`). Evidence on
  `linux-x86_64`: `linux-sprout-accessibility: ok`, `linux-sprout-orca: ok`.
  Limits: gate drives Down only (Up shares the handler); SelectAll and
  list-item actions/activation remain unexposed; mutations are Linux X11 only.
- 2026-12-20: Linux AT-SPI list/tab item children, Selection interface and
  Orca per-item speech: `gui_platform_window_accessible_items` packs the list
  selection index and item labels (no-op stubs on macOS/Windows/Wayland); the
  X11 provider creates stable synthetic `list item` child nodes (role 32) with
  names, row bounds, `SELECTABLE`/`SELECTED` states and exposes read-only
  `org.a11y.atspi.Selection` (`NSelectedChildren`, `GetSelectedChild`,
  `IsChildSelected`) on list/tab containers. Selection changes emit
  `StateChanged` (`selected`) and `SelectionChanged`. The external AT-SPI probe
  verifies three item children (`ATSPI_LIST_ITEMS count=3
  names=alpha.txt,beta.md,gamma.rs selected=alpha.txt`,
  `ATSPI_LIST_SELECTION count=1 name=alpha.txt`), and the real Orca 48.6 gate
  now hears `Files Lista com 3 itens`, `alpha.txt.` and, after changing the
  model selection to `beta.md`, `beta.md.`:
  `ORCA_SESSION_OK title=1 button=1 notes=1 text=1 list=1 item=beta.md`;
  `linux-sprout-accessibility: ok`, `linux-sprout-orca: ok` on `linux-x86_64`.
  Limits: per-item speech uses model-driven selection updates rather than
  keyboard traversal; mutating Selection methods and list-item actions return
  false.
- 2026-12-20: Linux Orca real-content navigation to list widget:
  `accessibility_gate.sd` now labels the fixture list `Files` when
  `SPROUT_A11Y_ORCA_CONTROL` is set, and `gate_session.sd` drives a third
  `FOCUS_LIST` control step after button/entry focus. Orca 48.6 speaks `Files`
  from the live AT-SPI tree; the gate requires `ORCA_FOCUSED_LIST` and
  `ORCA_SESSION_OK title=1 button=1 notes=1 text=1 list=1`. Evidence:
  `SPEECH OUTPUT: 'Files'`, `linux-sprout-orca: ok` on `linux-x86_64`.
  Limits: list items are not yet exposed as individual AT-SPI child nodes, so
  Orca reports the labeled list widget rather than per-item content.
- 2026-12-20: Native RichEdit rendering of per-run text styles on Windows:
  `win32_window_accessible_styles` now applies parsed `GuiTextStyle` runs to
  RichEdit through `CHARFORMAT2W`, covering font family/size, bold weight,
  italic/oblique, underline, strikethrough, superscript/subscript, foreground
  color and background color; empty/cleared styles restore the base format and
  selection/modify state. The Windows GUI smoke sets `RED BLUE` with a red
  styled run and blue background run, verifies `EM_GETCHARFORMAT` fields and
  scans a `PrintWindow` bitmap for red and blue pixels:
  `PASS: native RichEdit per-run text styles and colors rendered`,
  `windows-sprout-gui: ok`; `windows-sprout-accessibility: ok` remains green.
  Limits: this native rendering slice covers Win32 RichEdit only; macOS/Linux
  portable drawing still uses the base palette, and remaining roadmap UI5
  gaps stay open.
- 2026-12-20: Windows UIA SelectionItem IsSelected property-changed events:
  `seed_uia_item_change_selection` and `RemoveFromSelection` now raise
  `UiaRaiseAutomationPropertyChangedEvent` for
  `UIA_SelectionItemIsSelectedPropertyId` (`true -> false` on the previously
  selected item, `false -> true` on the new item) alongside the existing
  selection events. The external `IUIAutomation` probe subscribes on the list
  container with `TreeScope_Subtree`, selects `beta.md`, observes both boolean
  transitions and restores `alpha.txt`. Evidence:
  `PASS: external IUIAutomation SelectionItem IsSelected property changed events`,
  `windows-sprout-accessibility: ok` on the interactive Windows desktop.
  Limits: property-changed events cover Value, ToggleState,
  ExpandCollapseState, IsEnabled, Name, IsOffscreen, HelpText and
  SelectionItemIsSelected; other UIA properties remain without events.
- 2026-12-20: Per-run background color across GUI accessibility:
  `GuiTextStyle` gained `background` (`-1` or `0xRRGGBB`), exposed through
  `gui_widget_add_text_style_colors`/`backend_*_colors` while style/color
  wrappers remain compatible with `-1`; style serialization now carries an
  8th background field. Linux AT-SPI reports per-run `bg-color` (`#rrggbb`,
  default `#ffffff`), macOS NSAccessibility adds
  `NSAccessibilityBackgroundColorTextAttribute` NSColor plus RTF
  `NSBackgroundColorAttributeName` (snapshot `bg=0000ff`/`ffffff`), and
  Windows UIA maps `background` to `BackgroundColor` COLORREF (`-1` keeps
  `GetSysColor(COLOR_WINDOW)`) with mixed-range detection. Fixture uses red
  foreground `0xFF0000` and blue background `0x0000FF`:
  `ATSPI_ATTR_RUN ... fg-color=#ff0000 bg-color=#0000ff`,
  `PASS: native NSAccessibility per-run background color`,
  `PASS: external IUIAutomation TextPattern per-run background color`.
  Evidence: `gui_core_test.sd` `ok`, `linux-sprout-accessibility: ok`,
  `linux-sprout-orca: ok`, `macos-sprout-accessibility: ok`,
  `macos-sprout-gui: ok`, `windows-sprout-accessibility: ok`,
  `windows-sprout-gui: ok` (clean prefs, restored afterwards); hashes synced
  to Windows and macmini. Limits: colors are AX/AT-SPI/UIA/RTF metadata;
  native text drawing keeps the base editor palette.
- 2026-12-20: Per-run foreground color across GUI accessibility:
  `GuiTextStyle` gained `color` (`-1` inherit/native default or `0xRRGGBB`),
  exposed through `gui_widget_add_text_style_color`/`backend_*_color` while
  existing `gui_widget_add_text_style` remains compatible with `-1`; portable
  and Windows style serialization now carries the 7th color field. Linux
  AT-SPI reports per-run `fg-color` (`#rrggbb`, default `#000000`), macOS
  NSAccessibility adds `NSAccessibilityForegroundColorTextAttribute` NSColor
  plus RTF `NSForegroundColorAttributeName` (snapshot `color=ff0000`/`000000`),
  and Windows UIA maps `color` to `ForegroundColor` COLORREF (`-1` keeps
  `GetSysColor(COLOR_WINDOWTEXT)`) with mixed-range detection. The fixture
  uses red `0xFF0000`: `ATSPI_ATTR_RUN ... fg-color=#ff0000`,
  `PASS: native NSAccessibility per-run foreground color`,
  `PASS: external IUIAutomation TextPattern per-run foreground color`.
  Evidence: `gui_core_test.sd` `ok`, `linux-sprout-accessibility: ok`,
  `linux-sprout-orca: ok`, `macos-sprout-accessibility: ok`,
  `macos-sprout-gui: ok`, `windows-sprout-accessibility: ok`; hashes synced
  to Windows and macmini. Limits: colors are AX/AT-SPI/UIA/RTF metadata;
  native text drawing keeps the base editor palette, and further attributes
  remain open.
- 2026-12-20: Per-run vertical text position (superscript/subscript) across
  GUI accessibility: `GuiTextStyle.style` accepts canonical tokens
  `superscript`/`subscript` (after optional italic/oblique, underline and
  strikethrough) validated by a shared token-order grammar in `gui_core` and
  all native style parsers; style-name buffers were raised to 64 bytes. Linux
  AT-SPI exposes `text-position` (`super`/`sub`/`normal`), macOS
  NSAccessibility emits `NSAccessibilitySuperscriptTextAttribute`
  (`1`/`-1`/`0`, snapshot `position=`), and Windows UIA maps styled runs to
  `IsSuperscript`/`IsSubscript` booleans with mixed-range reserved detection.
  The fixture uses `superscript` on Linux/macOS and `subscript` on Windows:
  `ATSPI_ATTR_RUN ... style=italic-underline-strikethrough-superscript ...
  position=super`, `PASS: native NSAccessibility per-run vertical position
  attribute`, `PASS: external IUIAutomation TextPattern per-run subscript
  attribute`. Evidence: `gui_core_test.sd` `ok`, `linux-sprout-accessibility:
  ok`, `linux-sprout-orca: ok`, `macos-sprout-accessibility: ok`,
  `macos-sprout-gui: ok`, `windows-sprout-accessibility: ok`, and
  `windows-sprout-gui: ok`; hashes synced to Windows and macmini. Limits:
  vertical position is AX/AT-SPI/UIA metadata (native text drawing and RTF
  output do not shift glyph baselines); color/indent and further attributes
  remain open.
- 2026-12-20: Linux AT-SPI text layout attributes: the X11 AT-SPI provider
  now reports `direction=ltr`, `wrap-mode=word` and `justification=left` in
  `Text.GetAttributes`, `Text.GetDefaultAttributes` and
  `Text.GetAttributeValue` for text widgets. The external `atspi_probe.sd`
  verifies all three on the styled run, plain range fallback and default
  attributes, printing
  `ATSPI_LAYOUT_ATTRS direction=ltr wrap-mode=word justification=left`; evidence:
  `linux-sprout-accessibility: ok` and `linux-sprout-orca: ok`. Limits: these
  layout attributes are uniform widget-level values; color/indent and further
  AT-SPI attributes remain unimplemented.
- 2026-12-20: Sprout workbench unified layout:
  `sprout_workbench_windows.sd` now renders a top command bar (brand,
  workspace, `Search files or commands...  Ctrl+K` wired to the command
  palette, branch label), a clean Explorer (files/context only; SSH controls
  moved out), editor tabs at the top with legacy Save/Start LSP buttons
  removed from the chrome, and one contextual right panel (`AI`, `Preview`,
  `Remote` tabs) sharing the single trailing splitter instead of separate
  Preview and AI columns; Preview stays editor-adjacent inside the right panel
  and Remote owns the SSH input/host/key controls. The bottom dock adds
  `Terminal`/`Problems`/`Changes`/`References` tabs, a dedicated session strip
  and 220 px default height. Activity rail buttons are wired to Explorer,
  Terminal and AI panel actions; `win32_layout_leaf` widgets are skipped by
  anchor reflow so layout-tree leaves keep their tree geometry. Evidence:
  `gui_gates.sd windows-workbench` rebuilt from source and passed all gates
  including terminal layout (`PASS: terminal pane and both session surfaces
  fill the workbench width after creation, hide/show, and switching`),
  terminal sessions, LSP/VT, SSH lifecycle, AI SSE streaming, and workbench
  teardown on the interactive Windows desktop. Wireframe:
  `seed-apps/sprout/docs/review/sprout-layout-wireframe.svg`/`.png`.
- 2026-12-20: Windows UIA InvokePattern on list/tab items:
  `SeedUiaItemProvider` now implements `IInvokeProvider` and exposes
  `UIA_InvokePatternId` / `IsInvokePatternAvailable=true`; `Invoke` selects
  the item via the existing SelectionItem path (raising selected/removed/
  invalidated selection events) and then raises `UIA_Invoke_InvokedEventId` on
  the item provider. The external `IUIAutomation` probe gets InvokePattern on
  `gamma.rs` and `Tab Two`, matches Invoke event sender names, verifies
  `SelectionItemIsSelected=true`, and restores `alpha.txt`/`Tab One`. Evidence:
  `PASS: external IUIAutomation InvokePattern on list/tab items`,
  `windows-sprout-accessibility: ok` on the interactive Windows desktop;
  `windows-sprout-gui: ok` remains green. Limits: item Invoke performs
  selection (no separate activation/double-click callback), and other item
  patterns beyond SelectionItem/ScrollItem/Invoke remain unimplemented.
- 2026-12-20: Windows UIA HelpText property-changed event:
  `win32_widget_set_tooltip` now compares old/new tooltip text and raises
  `UiaRaiseAutomationPropertyChangedEvent` for `UIA_HelpTextPropertyId` on the
  widget provider when it changes. The external `IUIAutomation` probe
  subscribes a property-changed handler on the `Notes` edit for `HelpText`,
  writes a temp handshake file whose appearance makes the parent
  `win32_test_run_uia_probe` pump loop apply `uia-help-event` and later restore
  `Scratch notes`, and observes the event with the new value. Evidence:
  `PASS: external IUIAutomation HelpText property changed event`,
  `windows-sprout-accessibility: ok` on the interactive Windows desktop;
  `windows-sprout-gui: ok` remains green. Limits: property-changed events now
  cover Value, ToggleState, ExpandCollapseState, IsEnabled, Name, IsOffscreen
  and HelpText; other UIA properties still have no event subscription.
- 2026-12-20: Windows UIA IsOffscreen property-changed event:
  `IScrollItemProvider::ScrollIntoView` now computes the item's offscreen state
  before and after scrolling and raises `UiaRaiseAutomationPropertyChangedEvent`
  for `UIA_IsOffscreenPropertyId` on the item provider when it changes. The
  external `IUIAutomation` probe subscribes a property-changed handler to
  `item_last` for `IsOffscreen`, calls `ScrollIntoView`, and observes the
  Offscreen->Onscreen event alongside the existing bounds/offscreen check.
  Evidence:
  `PASS: external IUIAutomation IsOffscreen property changed event on ScrollIntoView`,
  `windows-sprout-accessibility: ok` on the interactive Windows desktop;
  `windows-sprout-gui: ok` remains green. Limits: property-changed events now
  cover Value, ToggleState, ExpandCollapseState, IsEnabled, Name and
  IsOffscreen; HelpText/other UIA properties still have no event subscription.
- 2026-12-20: Windows UIA Name property-changed event:
  `SeedUiaButtonProvider` caches the native non-text caption on attach and
  updates it on `WM_SETTEXT`; when the caption changes, the UIA provider raises
  `UiaRaiseAutomationPropertyChangedEvent` for `UIA_NamePropertyId` with the
  old/new BSTR values. The external out-of-process `IUIAutomation` probe
  registers a property-changed handler for `IsEnabled`+`Name` on the `Option`
  button, sends `WM_SETTEXT` to rename it to `Option Renamed`, checks the
  `Name` property and restored caption. Evidence:
  `PASS: external IUIAutomation Name property changed event`,
  `windows-sprout-accessibility: ok` on the interactive Windows desktop;
  `windows-sprout-gui: ok` remains green. Limits: property-changed events now
  cover Value, ToggleState, ExpandCollapseState, IsEnabled and Name;
  HelpText/other UIA properties still have no event subscription.
- 2026-12-20: macOS NSAccessibility moved/resized notifications: SGView
  overrides `setFrame:` and posts `NSAccessibilityMovedNotification` when the
  origin changes and `NSAccessibilityResizedNotification` when the size
  changes (incrementing the native notification count). The macOS
  accessibility gate measures notification counts around `Multiline` resize
  grow and a temporary move/restore:
  `PASS: native NSAccessibility moved/resized notifications posted`,
  `macos-sprout-accessibility: ok` on `macos-arm64`; `macos-sprout-gui: ok`
  remains green. Limits: notifications cover value/title/focus/selection/
  moved/resized; VoiceOver announcements, layout-changed and external AX
  trust remain outside the SSH gate.
- 2026-12-20: macOS NSAccessibility multi-selection text ranges: SGView now
  stores sorted non-overlapping UTF-16 selection ranges (1..4) and implements
  `accessibilitySelectedTextRanges` plus
  `setAccessibilitySelectedTextRanges:`. The setter validates NSValue range
  entries, clamps to text length, sorts by location and rejects overlapping or
  out-of-bound counts without changing state; singular
  `accessibilitySelectedTextRange` mirrors the first stored range and value
  replacement resets to a single caret. Changes post
  `NSAccessibilitySelectedTextChangedNotification`. The snapshot tests a
  two-range setter (`[0,2)`, `[4,7)` after reversed input) and overlap
  rejection then restores the caret:
  `PASS: native NSAccessibility selection/read interfaces`,
  `PASS: native NSAccessibility multi-selection ranges`,
  `macos-sprout-accessibility: ok` on `macos-arm64`; `macos-sprout-gui: ok`
  remains green. Limits: multi-selection is provider-side AX state only; the
  portable model/Win32 edit still paints one primary selection, and real
  VoiceOver/external AX trust remains out of the SSH gate.
- 2026-12-20: Windows UIA IsEnabled property-changed event:
  `button_uia_subclass_proc` now raises
  `UiaRaiseAutomationPropertyChangedEvent` for `UIA_IsEnabledPropertyId` on
  native `WM_ENABLE` transitions (`old=false`/`new=true` or reverse). The
  external out-of-process `IUIAutomation` probe registers a property-changed
  handler on the `Option` button, disables and re-enables it, checks
  `IsEnabled` property values false/true and waits for both Off and On events.
  Evidence:
  `PASS: external IUIAutomation IsEnabled property changed events (Off/On)`,
  `windows-sprout-accessibility: ok` on the interactive Windows desktop.
  Limits: property-changed events now cover Value, ToggleState,
  ExpandCollapseState and IsEnabled; other UIA properties still have no event
  subscription.
- 2026-12-20: Linux AT-SPI per-run underline/strikethrough text attributes:
  `native/linux_accessibility.inc` now exposes `underline` (`single`/`none`)
  and `strikethrough` (`true`/`false`) alongside `style` in
  `Text.GetAttributes`, `Text.GetAttributeRun`, `Text.GetAttributeValue` and
  `GetDefaultAttributes` (defaults `none`/`false`), derived from the existing
  per-run style tokens. The Linux fixture uses
  `italic-underline-strikethrough`, and the external AT-SPI probe verifies the
  styled [0,5) run (`underline=single`, `strikethrough=true`) against plain
  [5,7) (`none`/`false`) through both attribute dictionaries and
  `GetAttributeValue`. Evidence:
  `ATSPI_ATTR_RUN family=DejaVu Sans Mono size=14 weight=700
  style=italic-underline-strikethrough underline=single strikethrough=true
  start=0 end=5 plain_start=5 plain_end=7 plain_weight=400 plain_underline=none
  plain_strikethrough=false`, `linux-sprout-accessibility: ok`. Limits:
  run-level attributes still cover only family/size/weight/style/underline/
  strikethrough; color/link/etc. remain widget-level.
- 2026-12-20: macOS NSAccessibility per-run underline/strikethrough
  attributes: `sgp_ax_font_attributes` now emits
  `NSAccessibilityUnderlineTextAttribute` (0/1) and
  `NSAccessibilityStrikethroughTextAttribute` (bool) from style tokens,
  `accessibilityRTFForRange:` adds `NSUnderlineStyleAttributeName` /
  `NSStrikethroughStyleAttributeName`, and SGView's snapshot reports
  `underline`/`strike` per style run. The macOS fixture uses
  `italic-underline-strikethrough` on Notes and the gate verifies styled
  [0,5) underline=1/strike=1 against plain [5,7) underline=0/strike=0:
  `PASS: native NSAccessibility per-run decoration attributes`,
  `macos-sprout-accessibility: ok`. Limits: decoration attributes are
  metadata/AX/RTF only; native text drawing still uses the base font for
  styled runs.
- 2026-12-20: Windows UIA per-run strikethrough text attribute:
  `GuiTextStyle.style` now accepts canonical strikethrough combinations
  (including `strikethrough`, `italic-strikethrough` and
  `oblique-underline-strikethrough`); Linux/macOS style parsers accept the
  expanded vocabulary. The Windows UIA provider maps strikethrough tokens to
  per-run `TextDecorationLineStyle_Single` (1) and plain runs to
  `TextDecorationLineStyle_None` (0), includes `StrikethroughStyle` in
  mixed-range detection, and the external style probe checks styled `ready`
  strike=1, plain `か` strike=0, mixed reserved strike over the document, and
  `FindAttribute` strike 1 forward (`ready`) / 0 backward (`éか`). Evidence:
  `PASS: external IUIAutomation TextPattern per-run strikethrough attribute`,
  `windows-sprout-accessibility: ok`; existing `windows-sprout-gui: ok`
  remains green. Limits: run attributes still cover only
  family/size/weight/italic/underline/strikethrough; decoration tokens are
  carried in the existing style string.
- 2026-12-20: Windows UIA per-run underline text attribute:
  `GuiTextStyle.style` now accepts underline tokens (`underline`,
  `italic-underline`, `oblique-underline`) in addition to `normal`/`italic`/
  `oblique`; Linux/macOS style parsers accept the expanded vocabulary and
  macOS italic detection handles combinations. The Windows UIA provider maps
  underline tokens to per-run `TextDecorationLineStyle_Single` (1) and plain
  runs to `TextDecorationLineStyle_None` (0), includes `UnderlineStyle` in
  mixed-range detection, and the external style probe checks styled `ready`
  underline=1, plain `か` underline=0, mixed reserved underline over the
  document, and `FindAttribute` underline 1 forward (`ready`) / 0 backward
  (`éか`). Evidence:
  `PASS: external IUIAutomation TextPattern per-run underline attribute`,
  `windows-sprout-accessibility: ok`; existing `windows-sprout-gui: ok`
  remains green. Limits: `StrikethroughStyle` stays uniform None; run
  attributes still cover only family/size/weight/italic/underline and the
  temporary underline token is carried in the existing style string.
- 2026-12-20: Windows UIA ScrollPattern on tabs: SysTabControl32 providers now
  expose horizontal `IScrollProvider` using native tab scrolling metrics
  (cached item spacing, visible columns and maximum scroll units derived from
  item rects while briefly enabling `TCS_BUTTONS`/`TCM_SETCURFOCUS` under
  `WM_SETREDRAW`, restoring the original style so selection is preserved).
  The Windows fixture adds an 8-tab `scroll_tabs` control; the external probe
  verifies horizontal scrollability, view size in (0,100),
  `SetScrollPercent(50)` -> `LargeIncrement` increase -> reset 0, and that
  `Scroll One` stays selected:
  `PASS: external IUIAutomation tab ScrollPattern preserves selection`,
  `windows-sprout-accessibility: ok`; existing `windows-sprout-gui: ok`
  remains green. Limits: tab scroll is quantized by tab column; vertical tab
  scroll is unsupported; the temporary button-mode style toggle is restored
  before returning. The external probe timeout is 120 s to accommodate the
  longer event-wait suite.
- 2026-12-20: Windows UIA uniform Culture and decoration text attributes:
  `ITextRangeProvider::GetAttributeValue` now reports `UIA_CultureAttributeId`
  as the current Win32 user locale string, and
  `UIA_UnderlineStyleAttributeId`/`UIA_StrikethroughStyleAttributeId` as
  `TextDecorationLineStyle_None` (VT_I4 0); unsupported attributes such as
  `UIA_AnnotationTypesAttributeId` still return the reserved-not-supported
  value. The external style probe validates those uniform values (including
  matching `GetUserDefaultLocaleName`) and verifies `FindAttribute` for
  `UnderlineStyle` none over the whole `readyéか` document:
  `PASS: external IUIAutomation uniform Culture and decoration text attributes`,
  `windows-sprout-accessibility: ok`. Limits: text runs still carry only
  family/size/weight/italic overrides; per-run culture/underline/strikethrough
  styling remains open.
- 2026-12-20: Windows UIA added-selection and button Invoke events:
  `SelectionItemPattern.AddToSelection` now raises
  `ElementAddedToSelection` for a newly selected item (while switching still
  raises `ElementRemovedFromSelection` for the previous selection and
  `Selection_Invalidated` on the container), and button `Invoke` raises
  `UIA_Invoke_InvokedEventId` after posting its click. The external selection
  probe registers handlers for `ElementAddedToSelection` and
  `ElementRemovedFromSelection` on list/tab subtrees plus `Selection_Invalidated`
  on containers, verifies list/tab sender names for the added event, and
  registers an automation handler for `UIA_Invoke_InvokedEventId` on the `Open`
  button while invoking it; the accessibility gate drains that probe click
  together with the splitter sync event. Evidence:
  `PASS: external IUIAutomation ElementAddedToSelection events for list and tabs`,
  `PASS: external IUIAutomation Invoke event on button`,
  `windows-sprout-accessibility: ok`; existing `windows-sprout-gui: ok`
  remains green. Limits: selection stays single-selection; other UIA events
  and patterns remain open.
- 2026-12-20: Windows UIA list/tab selection event delivery: selecting a
  different list item or tab now raises `ElementRemovedFromSelection` for the
  previously selected item in addition to `ElementSelected` for the new item
  and `Selection_Invalidated` on the container. The external selection probe
  registers `IUIAutomationEventHandler` handlers for
  `UIA_SelectionItem_ElementSelectedEventId` and
  `UIA_SelectionItem_ElementRemovedFromSelectionEventId` on the list/tab
  subtree plus `UIA_Selection_InvalidatedEventId` on the container, matches
  sender names, verifies list `alpha->beta->alpha` and tab
  `Tab One->Tab Two->Tab One` delivery, and restores the prior selections.
  Evidence:
  `PASS: external IUIAutomation selection events for list and tabs`,
  `windows-sprout-accessibility: ok`; existing `windows-sprout-gui: ok`
  remains green. Limits: list/tab selection remains single-selection; only
  ElementSelected/ElementRemovedFromSelection/Selection_Invalidated events
  are covered, while other UIA events (structure/window/property events
  beyond Toggle/ExpandCollapse/Value/Text) remain open.
- 2026-12-20: Windows UIA ExpandCollapse splitter sync into `gui_core`:
  `SeedSplitter` Expand/Collapse from the UIA provider now posts
  `WM_SPROUT_SPLITTER_SYNC` to the main window, which queues `GUI_EVENT_POLL`;
  the Windows backend reconciles the native splitter collapsed flag into
  `gui_core` on `backend_window_next_event` and when
  `gui_splitter_is_collapsed` is queried. The external probe ends with
  `Collapse` so the gate observes and verifies the restored `Collapsed` state
  (`gui_splitter_is_collapsed`), restores expanded via
  `gui_splitter_set_collapsed`, and requires
  `PASS: gui_core splitter state synced from UIA ExpandCollapse events`,
  `windows-sprout-accessibility: ok`, and existing `windows-sprout-gui: ok`.
  The probe validation also now enforces all non-zero statuses (handling Win32
  C `int` negative returns), fixes stale style/range assertions, filters
  native ListBox scrollbar children from ListItem fragment checks, and restores
  the resized list in parent-client coordinates so point-hit checks do not
  depend on window cascade. Limits: the
  UIA element remains anchored to a hidden HWND helper; PartiallyExpanded and
  LeafNode states are not used; sync is driven by UIA Expand/Collapse events
  and public splitter calls, not arbitrary native pointer input.
- 2026-12-20: macOS NSAccessibility disabled action/focus guard: `SGView`
  `accessibilityActionNames` now returns no `AXPress` action when the disabled
  state bit is set, and `accessibilityPerformPress` returns `NO` for disabled
  controls (focus requests already rejected disabled views). The macOS gate
  adds a visible disabled `Unavailable` button and verifies snapshot metadata
  `enabled=0`, that `backend_test_accessibility_press` fails with an error,
  and that `backend_test_accessibility_focus` also fails. Evidence:
  `PASS: native NSAccessibility disabled button rejects press/focus actions`,
  `macos-sprout-accessibility: ok`; existing `macos-sprout-gui: ok` remains
  green. Limits: only the `AXPress` action and focus request are gated on the
  disabled bit; other custom AX actions are not implemented.
- 2026-12-20: Windows UIA ExpandCollapse property-changed event delivery: the
  external selection probe registers an
  `IUIAutomationPropertyChangedEventHandler` for
  `UIA_ExpandCollapseExpandCollapseStatePropertyId` on the splitter anchor and
  verifies `Collapse` delivers a Collapsed event and `Expand` delivers an
  Expanded event, in addition to checking the state property synchronously.
  Evidence:
  `PASS: external IUIAutomation ExpandCollapse property changed events (Collapsed/Expanded)`,
  `windows-sprout-accessibility: ok`; existing `windows-sprout-gui: ok`
  remains green.
- 2026-12-20: Windows UIA ExpandCollapsePattern on real splitter state:
  `win32_splitter_create` now creates a hidden child anchor HWND
  (`STATIC`, title `SeedUIAExpander`) under the main window and attaches a
  UI Automation splitter provider (`ControlType=Group`,
  `AutomationId=SeedUIASplitter`, `ClassName=Splitter`; Invoke/Toggle stay
  unavailable). The provider implements `IExpandCollapseProvider`:
  `get_ExpandCollapseState` maps native `SeedSplitter.collapsed` to
  `Expanded`/`Collapsed`, `Expand`/`Collapse` update the splitter collapsed
  flag, responsive-splitter flags and relayout the main window, and raise
  `UIA_ExpandCollapseExpandCollapseStatePropertyId` property-changed when the
  state changes; `UIA_IsExpandCollapsePatternAvailablePropertyId` and
  `UIA_ExpandCollapseExpandCollapseStatePropertyId` are exposed. The Windows
  fixture creates a splitter after `READY_SEMANTICS`; the external probe finds
  the anchor by root/class/title, checks availability and initial
  `Expanded`, calls `Collapse` -> `Collapsed`, checks the state property, then
  `Expand` -> `Expanded`. Evidence:
  `PASS: external IUIAutomation ExpandCollapsePattern on splitter`,
  `windows-sprout-accessibility: ok`; existing `windows-sprout-gui: ok`
  remains green. Limits: the UIA element is anchored to a hidden HWND helper
  (its `IsOffscreen` reports offscreen); UIA Expand/Collapse updates the native
  splitter state/layout while the Seed `gui_core` mirror is synchronized only
  by public `gui_splitter_*` calls; PartiallyExpanded/LeafNode states are not
  used.
- 2026-12-20: Windows UIA password and hidden-widget offscreen semantics: the
  main provider now exposes `UIA_IsPasswordPropertyId`, true only for text
  providers whose HWND has the `ES_PASSWORD` style and false for buttons/lists/
  tabs and ordinary edits. The external selection probe locates the password
  `Edit` sibling and hidden `Hidden` button, validates the password edit has
  `IsPassword=true`/`IsOffscreen=false`, and the hidden button has
  `IsOffscreen=true`/`IsPassword=false`, exercising the main provider's
  window/root visibility and parent-client intersection check. Evidence:
  `PASS: external IUIAutomation IsPassword and hidden IsOffscreen attributes`,
  `windows-sprout-accessibility: ok`; existing `windows-sprout-gui: ok`
  remains green. Limits: `IsPassword` checks only the edit `ES_PASSWORD` style
  (not a generic masked-state flag); `IsOffscreen` uses bounding-rect
  intersection and root visibility/minimized state, so partially clipped
  controls remain onscreen.
- 2026-12-20: Windows UIA external event delivery: the external probe now
  registers an `IUIAutomationPropertyChangedEventHandler` for
  `UIA_ToggleToggleStatePropertyId` on the `Option` button and verifies
  `Toggle` delivers Off then On property-changed events, and registers an
  `IUIAutomationFocusChangedEventHandler` before calling
  `IUIAutomationElement::SetFocus` on the `beta.md` list item. Provider
  fragment `SetFocus` now raises `UIA_AutomationFocusChangedEventId` for both
  list/tab item providers and main providers; the probe waits for the focus
  event whose sender is named `beta.md`. Evidence:
  `PASS: external IUIAutomation Toggle property changed events (Off/On)`,
  `PASS: external IUIAutomation AutomationFocusChanged event on list item SetFocus`,
  `windows-sprout-accessibility: ok`; existing `windows-sprout-gui: ok`
  remains green. Limits: focus-changed events are raised by provider
  `SetFocus` only (native focus changes from mouse/keyboard are not
  intercepted); Toggle property-changed coverage is limited to
  `UIA_ToggleToggleStatePropertyId`; external event clients must pump COM/Win32
  messages while waiting.
- 2026-12-20: Windows UIA item set/offscreen/help attributes: list/tab item
  providers now expose `UIA_PositionInSetPropertyId` (1-based item index) and
  `UIA_SizeOfSetPropertyId` (`LB_GETCOUNT`/`TCM_GETITEMCOUNT`), real
  `UIA_IsOffscreenPropertyId` computed from the item bounding rect intersected
  with the visible container client rect plus root visibility/minimized state,
  and item `UIA_HasKeyboardFocusPropertyId` when the container has focus and
  the item is selected. The main provider's `IsOffscreen` checks window/root
  visibility, minimized state and parent-client intersection; `UIA_HelpTextPropertyId`
  returns the native widget tooltip text. The external UIA probe validates
  list items `alpha`/`beta`/`item-23` positions 1/2/24 and size 24, verifies
  `item-23` is offscreen before `ScrollIntoView` and onscreen afterward, tab
  items positions 1/2 with size 2 and onscreen, and the `Notes` edit's
  `HelpText=Scratch notes` plus `IsOffscreen=false`. Evidence:
  `PASS: external IUIAutomation PositionInSet/SizeOfSet and IsOffscreen on list/tab items`,
  `PASS: external IUIAutomation HelpText and IsOffscreen on edit`,
  `windows-sprout-accessibility: ok`; existing `windows-sprout-gui: ok`
  remains green. Limits: partially clipped items count as onscreen; tab item
  keyboard focus reports only the selected focused item; HelpText reflects the
  native tooltip text only.
- 2026-12-20: macOS NSAccessibility external focus action: `SGView` implements
  `setAccessibilityFocused:`/`sgRequestAccessibilityFocus` and queues a native
  focus request event (kind 12) for the target child `SGView` when the target
  is enabled and not already focused. The portable backend processes kind 12
  through `portable_apply_focus_target`, requiring a visible/enabled widget
  with `GUI_SEMANTIC_ACTION_FOCUS`, then updates `gui_core` focus, calls native
  view focus and resyncs the accessibility window state (posting the focused
  notification). Test hooks `sgp_test_ax_focus`/`gui_platform_test_accessibility_focus`/
  `backend_test_accessibility_focus` find the view by label and drive the
  `setAccessibilityFocused:` path. The macOS gate focuses `Notes` through that
  action, requires the notification count to increase, and verifies the
  snapshot shows Notes `focused=1`, `Open folder` `focused=0` and
  `axfocus label=Notes`. Evidence:
  `PASS: native NSAccessibility external focus action`,
  `macos-sprout-accessibility: ok`; existing `macos-sprout-gui: ok` remains
  green. Limits: setting focused false is a no-op (focus moves by focusing
  another target); re-focusing an already focused view queues no event;
  VoiceOver/AXObserver remain TCC-blocked; the test hook targets views by
  accessibility label only.
- 2026-12-20: macOS NSAccessibility metadata and focus attributes: `SGView`
  now exposes `accessibilityEnabled` (disabled state bit), `accessibilityFocused`
  (synced focus bit), recursive `accessibilityFocusedUIElement`,
  `accessibilityWindow`, `accessibilityRoleDescription` (AppKit role
  description), `accessibilityLanguage` parsed from the fourth field of
  `sgp_window_accessible` packed metadata, and `accessibilityHelp` in snapshot
  metadata (`axmeta`). `sgSetAccessibleRole` no longer resets state/actions when
  called with `state:0` so metadata-only sync does not cause spurious focus
  transitions; `sgSetAccessibleState` posts
  `NSAccessibilityFocusedUIElementChangedNotification` when the focused bit
  changes. The macOS gate disables the `Explorer` label, focuses the
  `Open folder` button, requires the notification count to increase, and
  verifies snapshot `axmeta` rows for button/notes/label
  (`enabled`/`focused`/`help`/`language=seed`/`role_desc_ok`/`window_ok`) plus
  `axfocus label=Open folder`. Evidence:
  `PASS: native NSAccessibility focus notification posted`,
  `PASS: native NSAccessibility metadata attributes and focus state`,
  `macos-sprout-accessibility: ok`; existing `macos-sprout-gui: ok` remains
  green. Limits: AX focus is observation/notification only (external
  accessibility focus action is not implemented); VoiceOver/AXObserver remain
  TCC-blocked on the Macs.
- 2026-12-20: Windows UIA horizontal ScrollPattern on LISTBOX: LISTBOX
  creation now uses `WS_HSCROLL`, and item add/clear measures the widest item
  text (`GetTextExtentPoint32W` with the control font plus scaled padding) to
  set a real `LB_SETHORIZONTALEXTENT` when content overflows the client width.
  `IScrollProvider` horizontal metrics read `GetScrollInfo(SB_HORZ)`:
  `HorizontallyScrollable`, `HorizontalViewSize` (`page*100/extent`),
  `HorizontalScrollPercent` (`pos*100/max`) and `Scroll`/`SetScrollPercent`
  move the native scrollbar position via `WM_HSCROLL` `SB_THUMBPOSITION`
  (`SetScrollInfo` fallback for >16-bit positions). The Windows fixture makes
  item 23 `item-23-long-horizontal-scroll-content`; the external probe now
  requires `VerticallyScrollable=1` and `HorizontallyScrollable=1`, both view
  sizes in (0,100), initial horizontal percent near 0, horizontal
  `SetScrollPercent(50,-1)` -> 40..60, `Scroll(LargeIncrement,NoAmount)`
  increase -> reset 0 while vertical checks still pass. Evidence:
  `PASS: external IUIAutomation horizontal ScrollPattern on LISTBOX`,
  `windows-sprout-accessibility: ok`; existing `windows-sprout-gui: ok`
  remains green. Limits: tabs still do not expose ScrollPattern; horizontal
  overflow reduces LISTBOX client height by the scrollbar; large horizontal
  increments move by one viewport minus scaled 16px.
- 2026-12-20: Windows UIA TogglePattern and public checkable/checked API:
  added `gui_widget_set_checkable`/`is_checkable`/`set_checked`/`is_checked`
  shared wrappers (gui_core state on Linux/macOS; Win32 sync through
  `win32_widget_set_checkable`/`win32_widget_set_checked`). Button providers
  now implement `IToggleProvider` (`UIA_TogglePatternId=10015`) only when
  checkable (`UIA_IsTogglePatternAvailablePropertyId=true`), expose
  `UIA_ToggleToggleStatePropertyId` as VT_I4 Off(0)/On(1), sync initial state
  from `gui_widget_set_checked`, and raise the toggle-state property-changed
  event on `Toggle`; non-checkable buttons remain Invoke-only. Windows backend
  button clicks on checkable widgets flip gui_core checked and resync the
  native provider. The Windows fixture adds an `Option` checkable button
  initially checked; the external probe verifies availability property, initial
  On state, property On, and Toggle -> Off -> On. The gate then presses Option
  through the accessibility invoke path and verifies the click toggles
  `gui_widget_is_checked` off. Evidence:
  `PASS: external IUIAutomation TogglePattern state`,
  `PASS: checkable button click syncs checked state`,
  `windows-sprout-accessibility: ok`.
  Limits: ToggleState supports Off/On only (no Indeterminate); UIA Toggle does
  not synthesize a separate BN_CLICKED notification; Linux/macOS public
  checkable wrappers update the shared model without native AX/AT-SPI mapping.
- 2026-12-20: macOS NSAccessibility real multi-line widget and styled RTF:
  the shared Linux/macOS renderer now splits GUI_TEXT on CR/LF/CRLF, draws
  each logical line at its own origin (including empty lines), and scrolls a
  visible row window via `gui_widget_goto_line`; resize clamps the scroll
  window. `SGView` computes `accessibilityVisibleCharacterRange` from drawn
  visible line ranges, returns zero local/screen bounds for scrolled-out lines,
  ignores point hits outside visible line rects, and builds
  `accessibilityRTFForRange:` with real `NSFont` family/size/weight/italic runs
  instead of a plain system 12pt font. The macOS accessibility gate adds a
  `Multiline` text widget (380x82, 10 CRLF lines, 66 UTF-16 chars, bold
  `alpha`, italic `betaé`, and a bold-italic style run spanning
  `epsilon\r\nzeta`) and validates before/after scroll and resize:
  `axmulti ... visible=0,28 line_at=7 line0=0,7 line1=7,7 line5=37,6
  line9=61,5 beyond=1 theta_visible=0 bounds_frame_ok=1 hidden_empty=1
  position_ok=1 insertion_line=0 rtf_ok=1 rtf_styled=1`, then
  `gui_widget_goto_line(10)` -> `visible=43,23` with `insertion_line=9`,
  grow to 132px -> `visible=14,52`, shrink to 50px -> `visible=14,14`.
  Evidence:
  `PASS: native NSAccessibility multiline CRLF line/range/bounds/position/RTF`,
  `PASS: native NSAccessibility multiline scroll visible range and caret`,
  `PASS: native NSAccessibility multiline resize reflow`,
  `macos-sprout-accessibility: ok`; existing `macos-sprout-gui: ok`,
  `macos-sprout-editor: ok`, and `macos-sprout-terminal: ok` remained green.
  Limits: bounds/position still measure glyph widths with the system 12pt font
  and fixed 16px line pitch; styled runs affect RTF/attributes but not
  hit-test glyph widths; no horizontal scrolling or multi-range selection.
- 2026-12-20: Windows UIA ScrollItemPattern on list/tab items: item providers
  now implement `IScrollItemProvider` (`ScrollItemPattern`,
  `UIA_ScrollItemPatternId=10017`) and `UIA_IsScrollItemPatternAvailablePropertyId`.
  `ScrollIntoView` on LISTBOX computes the visible row window and moves
  `LB_SETTOPINDEX` just enough to bring the target item into view; on tabs it
  returns `S_OK` (already visible). The external selection probe obtains the
  last list item (`item-23`) through `FindAll`, resets vertical scroll to 0,
  calls `ScrollItemPattern.ScrollIntoView`, verifies vertical scroll percent
  becomes >0 and the item's bounding rectangle lies inside the list container,
  then resets scroll and calls `ScrollIntoView` on `Tab Two`. Evidence:
  `PASS: external IUIAutomation ScrollItemPattern ScrollIntoView`,
  `windows-sprout-accessibility: ok`, and existing `windows-sprout-gui: ok`
  remains green on the interactive Windows desktop.
- 2026-12-20: Windows UIA external point-hit verification: the
  `win32_uia_client_selection_probe` now brings the gate window topmost and
  calls `IUIAutomation::ElementFromPoint` at the center of the resized list's
  `beta.md` item and the `Tab Two` tab, verifying the returned element is the
  expected `ListItem`/`TabItem` fragment (provider fragment root
  `ElementProviderFromPoint`), then restores `HWND_NOTOPMOST`. Evidence:
  `PASS: external IUIAutomation ElementFromPoint fragment point-hit`,
  `windows-sprout-accessibility: ok`, and existing `windows-sprout-gui: ok`
  remains green on the interactive Windows desktop.
- 2026-12-20: Windows UIA ScrollPattern and fragment-tree robustness:
  LISTBOX providers now implement `IScrollProvider` (`ScrollPattern` id 10004)
  with real `LB_GETCOUNT`/`LB_GETITEMHEIGHT`/`LB_GETTOPINDEX`/`LB_SETTOPINDEX`
  metrics: vertically scrollable, vertical view size, percent and
  `ScrollAmount_*` small/large increments mapped to `LB_SETTOPINDEX`;
  horizontal scroll reports `NoScroll`/100% view and is never scrollable;
  `UIA_IsScrollPatternAvailablePropertyId` and QI/GetPatternProvider expose
  the pattern. The Windows accessibility fixture adds 24 list items and the
  external `win32_uia_client_selection_probe` now verifies:
  `FindAll(TreeScope_Children)` across all 24 list and 2 tab items (names,
  ControlType, bounds, RuntimeId); raw `IUIAutomationTreeWalker`
  First/LastChild, Parent (List/Tab control type), Next/PrevSibling;
  ScrollPattern (`VerticallyScrollable=1`, `HorizontallyScrollable=0`,
  `VerticalViewSize` in (0,100), `SetScrollPercent(50)`, `LargeIncrement`
  increase, reset `0`); and resizing the list HWND (`MoveWindow` +60/+40)
  updating container/item fragment bounding rectangles within bounds.
  Evidence:
  `PASS: external IUIAutomation fragment navigation, resized bounds and ScrollPattern`,
  `windows-sprout-accessibility: ok`, and existing
  `windows-sprout-gui: ok` remains green on the interactive Windows desktop.
  Limits: horizontal scroll and tab ScrollPattern are not implemented; list
  scrolling is item-row based (no pixel-smooth scrolling).
- 2026-12-20: Windows UIA fragment tree for list/tab items: list/tab container
  providers now implement `IRawElementProviderFragment` and
  `IRawElementProviderFragmentRoot`, while each item provider implements
  `IRawElementProviderFragment`. `Navigate` exposes `FirstChild`/`LastChild`
  on the container and `Parent`/`NextSibling`/`PreviousSibling` on items,
  `GetRuntimeId` returns a two-int `UiaAppendRuntimeId` array unique per
  container/index, `get_BoundingRectangle` uses `LB_GETITEMRECT`/
  `TCM_GETITEMRECT` mapped to screen coordinates, `get_FragmentRoot` returns
  the container root, `SetFocus` focuses the owning control, and the fragment
  root implements `GetFocus`/`ElementProviderFromPoint`. The external
  `win32_uia_client_selection_probe` now discovers items through
  `IUIAutomationElement::FindAll(TreeScope_Children, CreateTrueCondition)`
  (no native selection setup), verifies all 3 list items and 2 tab items
  including unselected ones, checks their `ControlType`, Name, non-empty
  `get_CurrentBoundingRectangle` and non-null `GetRuntimeId`, then exercises
  SelectionPattern/SelectionItemPattern (`alpha->none->alpha->beta->alpha` and
  Tab One/Tab Two) on the discovered children. Evidence:
  `PASS: external IUIAutomation SelectionPattern/SelectionItemPattern on list and tabs`,
  `windows-sprout-accessibility: ok`, and existing `windows-sprout-gui: ok`
  remains green on the interactive Windows desktop.
- 2026-12-20: Windows UIA SelectionPattern/SelectionItemPattern for list and
  tab controls: `sprout_win32.c` attaches the UIA provider to LISTBOX and
  SysTabControl32 widgets, exposing `ISelectionProvider`
  (`SelectionPattern`: `GetSelection`, `CanSelectMultiple=false`,
  `IsSelectionRequired=false` for list / `true` for tabs) and dynamic
  `ISelectionItemProvider` children (`SelectionItemPattern`: `Select`,
  `AddToSelection`, `RemoveFromSelection`, `IsSelected`,
  `SelectionContainer` plus item Name/ControlType/IsEnabled/IsSelected and
  `IsSelectionItemPatternAvailable` properties). List selection uses
  `LB_SETCURSEL`/`LB_GETCURSEL` (single selection, clearing with index -1) and
  tabs use `TCM_SETCURSEL`/`TCM_GETCURSEL`; item actions raise
  `ElementSelected`/`ElementRemovedFromSelection` and
  `Selection_Invalidated` events. The external
  `win32_uia_client_selection_probe` finds the sibling list/tab controls,
  verifies list `CanSelectMultiple=0`/`IsSelectionRequired=0`, gets retained
  item providers through SelectionPattern, checks IsSelected and
  SelectionContainer, removes (`alpha->none`), adds (`none->alpha`), switches
  to `beta` and calls SelectionItemPattern.Select on retained `alpha`/`beta`
  providers (`alpha->beta->alpha->beta`), then verifies tab
  `CanSelectMultiple=0`/`IsSelectionRequired=1` with Tab One/Tab Two
  selection. Evidence:
  `PASS: external IUIAutomation SelectionPattern/SelectionItemPattern on list and tabs`
  and `windows-sprout-accessibility: ok` on the interactive Windows desktop;
  the existing interactive `windows-sprout-gui: ok` gate also remains green.
  Limits: list/tab controls are single-selection (no native multi-select list
  style because it breaks existing `LB_SETCURSEL` smoke behavior); selection
  items are exposed through SelectionPattern collections rather than a full
  fragment child tree; richer list/edit child patterns and additional UIA
  events remain open.
- 2026-12-20: Windows UIA real multi-selection in the edit provider:
  `SeedUiaButtonProvider` now maintains up to 4 sorted non-overlapping
  selections and reports `SupportedTextSelection_Multiple`.
  `ITextProvider::GetSelection` returns the full range array;
  `ITextRangeProvider::Select` resets to one range, `AddToSelection` inserts
  non-overlapping ranges (rejecting overlaps with `E_INVALIDARG`, dropping a
  stale degenerate caret, and moving the caret on a degenerate add), and
  `RemoveFromSelection` removes matching ranges, collapses the last one to a
  degenerate caret at its start, and keeps the native edit selection synced to
  a remaining/primary range while raising `TextSelectionChanged`. Native
  mouse/keyboard/edit messages (`WM_LBUTTONDOWN`/`WM_KEYDOWN`/`WM_CHAR`/
  `WM_PASTE`/`WM_CUT`/`WM_CLEAR`/`WM_UNDO`) and `WM_SETTEXT` clear the
  provider collection so native interaction falls back to the control's live
  single selection. The out-of-process UIA probe sets the multi-line/page
  fixture, verifies `SupportedTextSelection_Multiple`, `Select("alpha")`,
  adds `beta` and `third` to get 3 ranges in sorted order, verifies an
  overlapping `lph` AddToSelection fails without changing the collection,
  removes `beta` and `third` leaving `alpha`, and removes the last range to
  verify degenerate collapse. Evidence:
  `PASS: external IUIAutomation range units and multi-selection semantics`
  and `windows-sprout-accessibility: ok` on the interactive Windows desktop.
  Limits: selection collection is provider-side (the native Edit/RichEdit
  still paints one primary selection/caret); list/edit control patterns and
  additional UIA attributes remain open.
- 2026-12-20: Android AAB NDK integration and real arm64 16 KiB NDK gate:
  `package_android_aab.sd` now compiles `libseedgardenndk.so` with the NDK
  Clang API 24 wrappers for both `x86_64` and `arm64-v8a`
  (16 KiB max/common page size), stages it under `base/lib/<abi>/`, records
  `ndk_c_library`/`ndk_activity`/`ndk_api=24`/`ndk_source_sha256` in the AAB
  descriptor, and signs it. `android_aab_gate.sd` validates both ABI NDK
  libraries via `bundletool validate`, lists them in the universal APK,
  launches `.SeedNdkActivity` after `.SeedBackendActivity` and verifies
  `onCreate seed=42 c=42 abi=<x86_64|arm64-v8a> api=24` plus direct
  `nativeloader` loading of `libseedgardenndk.so`. Evidence:
  - x86_64 `seed-avd` (page_size=4096): `PASS: AAB universal APK loads Seed
    and NDK JNI in SeedNdkActivity (x86_64)` and
    `seed-garden-android-aab-gate: ok ... ndk_library=libseedgardenndk.so
    ndk_c=42 ndk_api=24 direct_apk_load=1`.
  - arm64 `seed-avd-arm64-16k` on `macmini` (NDK r30 installed via
    `sdkmanager ndk;30.0.16248370`, page_size=16384): same PASS for
    `(arm64-v8a)` and `... arch=aarch64 page_size=16384 ...`.
  `android_ndk_gate.sd` was also run with ABI `arm64-v8a` on the 16 KiB AVD:
  `PASS: NDK C/JNI activity logs ... onCreate seed=42 c=42 abi=arm64-v8a
  api=24` and `seed-garden-android-ndk-gate: ok package=org.seedlang.seedgarden
  abi=arm64-v8a arch=aarch64 page_size=16384
  ndk_library=libseedgardenndk.so seed_jni=42 ndk_c=42 ndk_api=24
  direct_apk_load=1 forced_stop=1 uninstalled=1`; the x86_64
  `android_ndk_gate` regression remains green. Production signing/store,
  AAB release signing and broader NDK C app/runtime surface remain open.
- 2026-12-20: Android NDK C/JNI toolchain slice: new
  `seed-apps/seed-garden/android/ndk/seedgarden_ndk.c` and
  `SeedNdkActivity.java` load both the Seed JNI library (`libseedgarden.so`)
  and an NDK Clang C/JNI library (`libseedgardenndk.so`) in one Activity and
  verify `nativeAdd(20,22)=42` plus C `nativeCAdd(20,22)=42`, compile-time API
  `__ANDROID_API__=24` and ABI string. `package_android.sd` gained an optional
  fourth argument `ndk` that discovers `ANDROID_NDK_HOME` or
  `<sdk>/ndk/<version>`, compiles the C source with the NDK LLVM wrapper for
  API 24 (`x86_64-linux-android24-clang` / `aarch64-linux-android24-clang`,
  `-Wl,-z,max-page-size=16384 -Wl,-z,common-page-size=16384`), packs it
  uncompressed/16 KiB aligned and records `ndk_c_library`,
  `ndk_activity`, `ndk_api=24` and `ndk_source_sha256` in the descriptor.
  New `tests/android_ndk_gate.sd` packages with `ndk`, verifies descriptor
  metadata, installs/launches `.SeedNdkActivity` on `seed-avd` (x86_64,
  page_size=4096) and checks the logcat line
  `onCreate seed=42 c=42 abi=x86_64 api=24`, direct APK loading
  (`base.apk!/lib/x86_64/libseedgardenndk.so`, `direct_apk_load=1`),
  force-stop and uninstall. Evidence:
  `seed-garden-android-ndk-gate: ok package=org.seedlang.seedgarden
  abi=x86_64 arch=x86_64 page_size=4096
  ndk_library=libseedgardenndk.so seed_jni=42 ndk_c=42 ndk_api=24
  direct_apk_load=1 forced_stop=1 uninstalled=1`; an arm64-v8a NDK package
  cross-build also verified `libseedgardenndk.so` as ELF64 AArch64 Android 24
  built by NDK r30 (30.0.16248370) with 0x4000 LOAD alignment, and the existing
  x86_64 `android_package_test` gate remains green. Production signing/store,
  Play/AAB release keys, full NDK app C surface and physical-device gates
  remain open.
- 2026-12-20: macOS NSAccessibility RTF/position/insertion interfaces on
  SGView: `accessibilityRTFForRange:` returns RTF data generated from the
  range substring with a system 12pt font via `NSAttributedString`
  (`NSRTFTextDocumentType`), `accessibilityRangeForPosition:` maps a screen
  point to the composed-character range under it using the same approximated
  per-line metrics as range bounds, and `accessibilityInsertionPointLineNumber`
  returns the 0-based line of the selected/caret range. The snapshot now
  validates RTF header bytes, position at the center of character index 1
  (`e`) returning `1,1`, and insertion line 0, printing
  `axparam label=Notes insertion_line=0 rtf_ok=1 rtf_bytes=... position_ok=1
  position_range=1,1`. Evidence on `macos-arm64`:
  `PASS: native NSAccessibility RTF/position/insertion interfaces` and
  `macos-sprout-accessibility: ok`; external AXObserver/VoiceOver trust
  remains open.
- 2026-12-20: macOS NSAccessibility line/range bounds interfaces on SGView:
  `accessibilityVisibleCharacterRange` returns the whole value as visible,
  `accessibilityLineForIndex:` counts 0-based CR/LF/CRLF lines,
  `accessibilityRangeForLine:` returns the UTF-16 line range including its
  terminator (or `{NSNotFound,0}` out of range),
  `accessibilityBoundsForRange:` measures per-line local rectangles using the
  system 12pt font and the SGView text line origins, and
  `accessibilityFrameForRange:` converts that local rectangle with
  `NSAccessibilityFrameInView`. The snapshot test hook verifies the line and
  range methods plus local/screen rectangle dimensions and appends
  `axrange label=Notes visible=0,7 line_at=5 line=0 line_range=0,7 frame_ok=1`
  with the computed bounds/frame. Evidence on `macos-arm64`:
  `PASS: native NSAccessibility line/range bounds interfaces` and
  `macos-sprout-accessibility: ok`; external AXObserver/VoiceOver trust
  remains open.
- 2026-12-20: macOS NSAccessibility selection/read interfaces on SGView:
  `sgp_window_accessible_text` now converts the portable UTF-8 code-point caret
  to a UTF-16 range and stores it as the degenerate selection, value
  replacement resets the selection, and `SGView` implements
  `accessibilityNumberOfCharacters`,
  `accessibilitySelectedTextRange`/`setAccessibilitySelectedTextRange:`,
  `accessibilitySelectedText`, `accessibilitySelectedTextRanges` (single-range
  array), `accessibilityStringForRange:` and
  `accessibilityRangeForIndex:` (composed-character ranges). Selection changes
  post `NSAccessibilitySelectedTextChangedNotification`; the snapshot test
  hook exercises all methods including a temporary non-empty [0,5) selection
  probe and restores the caret selection. Evidence on `macos-arm64`:
  `axread label=Notes count=7 selection=7,0 selected= probe_selection=0,5
  probe_text=ready string=ready index_at=5 index_range=5,1`,
  `PASS: native NSAccessibility selection/read interfaces` and
  `macos-sprout-accessibility: ok`; external AX/Observer trust and VoiceOver
  remain open.
- 2026-12-20: Windows UIA TextPattern range units and single-selection
  semantics: `Move`, `MoveEndpointByUnit` and `ExpandToEnclosingUnit` now
  implement `Character`, `Format`, `Word`, `Line`, `Paragraph`, `Page` and
  `Document` over the edit/RichEdit text (UTF-16 units; lines include their
  terminators, words include trailing break chars, paragraphs absorb trailing
  blank lines, pages split at form feed, format runs follow effective
  `GuiTextStyle`/default attributes). The provider keeps truthful
  `SupportedTextSelection_Single` behavior: `AddToSelection` truncates to the
  new single range (degenerate ranges move the caret), `RemoveFromSelection`
  collapses a matching selected range to a degenerate caret and raises
  `TextSelectionChanged`, and `GetSelection` returns one range. The external
  `uia_probe.sd` now runs `win32_uia_client_range_probe`, which sets a
  multi-line/page fixture through ValuePattern, checks Character/Word/Line/
  Paragraph/Page Moves and endpoint moves, Format runs
  (`ready`/`éか`), selection truncation/collapse, and restores
  `uia-external`; `win32_uia_client_style_probe` also verifies Format
  expansion/movement/endpoints on the styled fixture. Evidence:
  `PASS: external IUIAutomation range units and single-selection semantics`
  and `windows-sprout-accessibility: ok` on the interactive Windows desktop.
  True disjoint multi-selection/multi-range collections remain open (Win32
  edit controls are single-selection).
- 2026-12-20: Windows UIA text range semantics and attribute coverage:
  `ITextRangeProvider::GetAttributeValue` now evaluates the effective
  attribute across the whole range, returning the UIA core reserved mixed
  value (`UiaGetReservedMixedAttributeValue`, VT_UNKNOWN) when font
  name/size/weight/italic varies over mixed styled/plain runs and the reserved
  not-supported value (`UiaGetReservedNotSupportedValue`) for unsupported
  attribute IDs instead of an empty success VARIANT. Uniform ranges still
  return native values, and `UIA_IsHiddenAttributeId`,
  `UIA_IsSuperscriptAttributeId` and `UIA_IsSubscriptAttributeId` report
  uniform false values. `ITextRangeProvider::FindAttribute` now searches
  forward/backward through the range and returns the contiguous matching
  subrange instead of comparing only the starting range; the external
  `win32_uia_client_style_probe` verifies mixed FontName/FontSize/FontWeight/
  IsItalic equality with the client `ReservedMixedAttributeValue`, unsupported
  UnderlineStyle equality with `ReservedNotSupportedValue`, uniform
  read-only/hidden/superscript false, and forward/backward FindAttribute
  (`FontWeight=700` -> `ready`, `FontWeight=400` -> `éか`). Evidence:
  `PASS: external IUIAutomation mixed-range attributes and FindAttribute` and
  `windows-sprout-accessibility: ok` on the interactive Windows desktop.
- 2026-12-20: GUI native UI5 per-run text attributes on macOS and Windows:
  `sgp_window_accessible_styles` in `native/macos.m` parses the same bounded
  `GuiTextStyle` run encoding as Linux, converts UTF-8/code-point offsets to
  UTF-16 ranges against the current value and clears stale runs on value
  replacement; SGView implements `accessibilityAttributedStringForRange:`
  (`NSAccessibilityFontTextAttribute` with family/name/size plus macOS 26
  bold/italic text attributes) and `accessibilityStyleRangeForIndex:` for
  styled and default ranges. On Windows `win32_window_accessible_styles` in
  `sprout_win32.c` validates runs against the edit text, stores UTF-16 offsets
  and makes `ITextRangeProvider::GetAttributeValue` return per-run
  `FontName`/`FontSize`/`FontWeight`/`IsItalic` overrides (plain ranges keep
  the native control font); `WM_SETTEXT`/`ValuePattern.SetValue` clear stale
  runs. `seed_gui_backend/windows.sd` syncs runs after add/clear and text
  replacement through `gui_platform_window_accessible_styles`. Evidence:
  macOS arm64 `gui_gates accessibility` prints
  `PASS: native NSAccessibility per-run text attributes` and
  `macos-sprout-accessibility: ok` (snapshot verifies styled [0,5)
  `DejaVu Sans Mono` size 14 bold=1 italic=1 and plain [5,7) size 12
  bold=0 italic=0); Windows `gui_gates windows-accessibility` runs the
  out-of-process `IUIAutomation` style probe before SetValue and prints
  `PASS: external IUIAutomation TextPattern per-run font attributes` and
  `windows-sprout-accessibility: ok` (styled `ready` range returns
  family/size/weight/italic overrides, plain `か` returns weight=400 and
  italic=0). Limits: run attributes cover family/size/weight/style only;
  Windows mixed ranges use the style at the range start, macOS bold is
  derived from weight >= 600, and only macOS arm64 ran this new check.
- 2026-12-20: Android App Bundle (AAB) packaging slice:
  `seed-apps/seed-garden/tools/package_android_aab.sd` builds a dual-ABI
  `.aab` (`x86_64` + `arm64-v8a` native libraries plus dex/proto manifest and
  resources), test-signs it with the generated test-only key, verifies the
  JAR signature and writes `seed-garden-android.aab.sha256` plus
  `seed-garden-android-aab-package.txt`. New
  `seed-apps/seed-garden/tests/android_aab_gate.sd` (requires
  `BUNDLETOOL_JAR`) validates the bundle with bundletool 1.18.3, builds a
  universal APK, checks both ABIs, `versionCode=1`/`versionName=1.0`,
  minSdk 24/targetSdk 36 and `zipalign -c -P 16 4`, then installs/launches
  `.SeedBackendActivity` on x86_64 `seed-avd`, verifies
  `image=174162038` and `direct_apk_load=1`, force-stops and uninstalls.
  Evidence on x86_64 `seed-avd` (page_size=4096) and arm64
  `seed-avd-arm64-16k` on `macmini` (page_size=16384):
  `PASS: AAB validated and universal APK has both ABIs, 16 KiB alignment and versionCode=1`
  and `seed-garden-android-aab-gate: ok package=org.seedlang.seedgarden
  format=aab abis=x86_64,arm64-v8a activity=.SeedBackendActivity
  arch=x86_64 page_size=4096 version_code=1 image=174162038
  direct_apk_load=1 forced_stop=1 uninstalled=1` / `arch=aarch64
  page_size=16384 ...`; the gate ad-hoc signs its compiled tool where
  `codesign` exists. Signing remains test-only
  and AAB bytes are not reproducible; production upload/Play keys, store
  submission, NDK C toolchain and physical-device gates remain open.
- 2026-12-19: GUI native UI5 per-run AT-SPI text attributes: `GuiWidget`
  carries bounded `List[GuiTextStyle]` runs and `gui_core`/`seed_gui` expose
  `gui_widget_add_text_style`/`clear_text_styles`/`text_style_count`
  (1..32 non-overlapping sorted UTF-8 character ranges with family/size/
  weight/style validation; text replacement clears stale runs). Portable
  Linux/macOS syncs runs to the X11 AT-SPI provider via
  `sgp_acc_node_styles` and emits `TextAttributesChanged`; `Text.GetAttributes`,
  `GetAttributeRun` and `GetAttributeValue` report per-character overrides and
  run boundaries while `GetDefaultAttributes` keeps widget defaults. The
  external `atspi_probe.sd` gate checks a styled [0,5) run (`DejaVu Sans Mono`,
  size 14, weight 700, italic) against plain [5,7):
  `ATSPI_ATTR_RUN family=DejaVu Sans Mono size=14 weight=700 style=italic
  start=0 end=5 plain_start=5 plain_end=7 plain_weight=400` and
  `linux-sprout-accessibility: ok`; `gui_core_test` covers bounds/overlap/
  replace/clear, macOS prints `macos-sprout-accessibility: ok`, Windows
  cross-build compiles, and `linux-sprout-orca: ok` remains green.
- 2026-12-19: Android APK packaging now uses the production-style 16 KiB
  native-library layout: `package_android.sd` stores `libseedgarden.so` and
  `libseedgardengui.so` uncompressed via `jar uf0`, aligns with
  `zipalign -P 16 4`, sets `android:extractNativeLibs="false"`, verifies the
  signed APK with `zipalign -c -P 16 4`, and records
  `native_libs=uncompressed`, `native_lib_alignment=16384`,
  `extract_native_libs=false` in the descriptor. `android_backend_activity_gate.sd`
  checks the nativeloader path `base.apk!/lib/<abi>/libseedgardengui.so`
  (`direct_apk_load=1`). Evidence: x86_64 `seed-avd` (page_size=4096) and
  arm64 `seed-avd-arm64`/`seed-avd-arm64-16k` (page_size=4096|16384) all pass
  install/launch/render/tap/teardown with direct APK loading; package gate
  passes x86_64 and both arm64 AVDs with 16 KiB-aligned stored libraries
  (`bytes=594476` x86_64, `bytes=1778226` arm64). Signing remains test-only
  and APK bytes are not reproducible; production upload/Play keys, NDK C
  toolchain and physical-device gates remain open.
- 2026-12-19: GUI native UI5 real Orca session on Linux: the X11 AT-SPI
  provider now tracks top-level `ACTIVE` state from X focus events/focus
  requests and emits `StateChanged` events for `active`, `focusable`,
  `focused`, `showing`, `visible`, `editable`, `read-only`, `selectable`,
  `enabled` and `sensitive`; `accessibility_gate.sd` gained an env-controlled
  sequence (`SPROUT_A11Y_ORCA_CONTROL`) to focus widgets after startup. New
  `gui_gates.sd orca` runs real Orca 48.6 under Xvfb + `dbus-run-session`
  (`session_orca` in `gate_session.sd`), focuses the `Open folder` button then
  the `Notes` entry through the control file, stops Orca and validates the
  flushed speech log. Evidence on `linux-x86_64` (`linux-sprout-orca: ok`):
  `SPEECH OUTPUT: 'Sprout Accessibility Gate quadro'`,
  `'Open folder botão.'`, `'Notes entrada readyéか.'` and
  `'Scratch notes.'`; the existing `gui_gates accessibility` gate still passes
  (`linux-sprout-accessibility: ok`). Windows/macOS assistive-client mappings,
  richer real-content Orca navigation and production language IME engines
  remain open.
- 2026-12-19: Android x86-64 shared-library private arena + Activity/JNI
  parity: new `seedc` mode `android-x86-64` (ET_DYN at vaddr 0) reserves the
  64 MiB private arena in the RW segment tail and emits `R_X86_64_RELATIVE`
  relocations (`DT_RELA`/`DT_RELASZ`/`DT_RELAENT`) for the heap cursor/end,
  desk pointer, string/buffer pointer slots (heap addends patched after the
  final data layout). Generated desk/floor loads use RIP-relative slots
  instead of `%gs` because Android ART owns `%gs` for its own TLS (an
  `ARCH_SET_GS` prologue crashed ART). `tools/package_android.sd` now builds
  and packages `libseedgardengui.so` for both x86_64 and arm64-v8a (descriptor
  `ui_library=libseedgardengui.so`); `tests/android_backend_activity_gate.sd`
  accepts an optional `[abi]` (default arm64-v8a; x86_64 defaults to
  `seed-avd`). Evidence on local Android 16 x86_64 `seed-avd`:
  `seed-garden-android-backend-activity-gate: ok
  package=org.seedlang.seedgarden activity=.SeedBackendActivity abi=x86_64
  arch=x86_64 page_size=4096 image=174162038 painted=66 touches=1
  frame_target=1002 private_arena=1 forced_stop=1 uninstalled=1`; arm64
  4 KiB/16 KiB reruns still pass (`abi=arm64-v8a arch=aarch64
  page_size=4096|16384`); local `android_package_test.sd` x86_64 still passes
  (`lifecycle=resumed render=ok teardown=absent`) and `make shared-lib`
  prints `shared-lib: ok`.
- 2026-12-19: GUI native UI7 iOS Swift/UIKit/CoreGraphics host slice:
  `seed-apps/seed-garden/tests/ios_garden_lib.sd` now exports
  `seed_garden_backend_render(out,width,height,insets)` (builds the shared
  Seed Garden tree from `gui_core`/`gui_mobile`/`gui_backend_ios`, applies
  packed safe-area insets, writes RGBA and returns `checksum=174162038`) and
  `seed_garden_backend_tap(x,y)` (returns routed target `1002`).
  `ios_garden_app.swift` gained `SeedGardenBackendView: UIView`, which draws
  the CoreGraphics image in a real hosted UIKit view, forwards touches and
  logs `backend-ui render reason=selfcheck view=SeedGardenBackendView
  hosted=1 size=96x112 checksum=174162038` plus
  `backend-ui tap reason=selfcheck x=8 y=24 target=1002`, and is wired into
  the app's scene layout/self-check. New
  `tests/ios_garden_uikit_gate.sd` compiles the dylib + `SeedGarden.app`,
  installs/launches it on `Seed iOS Test`, validates both logs, after-tap
  rerender and a screenshot, then terminates/uninstalls and shuts down the
  simulator. Evidence on the arm64 `macmini`:
  `seed-garden-ios-backend-uikit-gate: ok package=org.seedlang.seedgarden
  view=SeedGardenBackendView abi=ios-simulator-arm64 device=Seed iOS Test
  image=174162038 painted=66 hosted=1 target=1002 screenshot=ok terminated=1
  uninstalled=1`. VoiceOver semantics, production/system IME, device
  signing/store and physical-device runs remain open.
- 2026-12-19: GUI native UI7 Android private-arena + Activity/JNI backend
  integration: `seed-apps/seed-garden/android/libseedgardengui.sd` imports the
  real `garden.sd` + `gui_core` + `gui_mobile` + `gui_backend_android`, builds
  the 96x112 Seed Garden tree, routes lifecycle/touch through the shared
  backend and renders `checksum=174162038`, `painted=66` into an RGB pixel
  cache. `SeedBackendActivity.java` (`System.loadLibrary("seedgardengui")`)
  hosts a `SeedBackendView` that displays the native bitmap, forwards
  lifecycle/touch callbacks through new JNI exports and logs
  `SeedBackend render 96x112 checksum=174162038 native_checksum=174162038
  painted=66 touches=0 frame_target=0`; an `adb shell input tap 90 535`
  produces `touch action=1 pointer=0 x=8 y=24 rc=0 count=1` and
  `render ... touches=1 frame_target=1002`. `AndroidManifest.xml` declares
  `.SeedBackendActivity`; `tools/package_android.sd` compiles all Java sources
  and, for both arm64-v8a and x86_64, also builds/packages
  `libseedgardengui.so` with descriptor fields `ui_activity`/`ui_library`. New
  `tests/android_backend_activity_gate.sd` build/install/launch/tap/force-stop/
  uninstall the arm64-v8a APK on both Android 16 arm64 AVDs on the `macmini`:
  `seed-garden-android-backend-activity-gate: ok
  package=org.seedlang.seedgarden activity=.SeedBackendActivity abi=arm64-v8a
  arch=aarch64 page_size=4096|16384 image=174162038 painted=66 touches=1
  frame_target=1002 private_arena=1 forced_stop=1 uninstalled=1`.
  Regression: the x86_64 MP5 package gate still prints
  `seed-garden-android-package-gate: ok ... lifecycle=resumed render=ok
  teardown=absent`. iOS Swift/UIKit host binding of `gui_backend_ios`,
  production signing/store and physical-device gates remain open.
- 2026-12-19: GUI native UI7/IOS6 iOS `gui_core` backend slice:
  `seed-libs/gui_platform/src/gui_backend_ios.sd` adds the pure-Seed iOS
  backend over `gui_mobile`/`gui_core` (surface/density/slop, lifecycle
  queueing, view safe-area insets via `gui_backend_ios_insets` with
  `safe_width`/`safe_height`, touch/key/IME dispatch, `GuiMobileFrame`
  draining, tap focus/activation, focused IME pre-edit/cancel and deterministic
  tree render checksum). New `seed-libs/gui_platform/tests/gui_backend_ios_test.sd`
  verifies lifecycle refusal/teardown, surface resize, valid/oversized
  safe-area insets, tap/IME/key behavior, render pixels and no-window
  fail-closed rendering (`ok`). New
  `seed-apps/seed-garden/tests/ios_garden_backend_smoke.sd` builds the real
  Seed Garden tree with safe-area `96x96` and renders `board=1 score=900
  moves=21 checksum=290078498 pixels=32270 image=174162038 painted=66
  backend_checksum=174162038 safe=96x96 ppm=ok`;
  `tests/ios_garden_backend_gate.sd` compiles host + `ios-simulator-arm64`
  binaries, boots/cleans up the simulator device, compares filtered output and
  checks simulator PPM size and host SHA-256. Evidence on the arm64 `macmini`
  with `Seed iOS Test`:
  `seed-garden-ios-backend-gate: ok package=seed-garden abi=ios-simulator-arm64
  device="Seed iOS Test" image=174162038 pixels=32270 painted=66
  ppm_sha256=2dad77cb8fc1928d0710d20274ecf33ac12fc4befcd384d261422e4d70eacab7
  host_equal=1`. This is a standalone simulator ELF slice; wiring it into the
  Swift/UIKit/CoreGraphics host, VoiceOver semantics, device signing and
  physical-device runs remain open.
- 2026-12-19: GUI native UI7 Android `gui_core` backend slice:
  `seed-libs/gui_platform/src/gui_backend_android.sd` implements a pure-Seed
  Android backend over `gui_mobile`/`gui_core` (surface size/density/slop,
  lifecycle queueing, touch/key/IME dispatch, `GuiMobileFrame` draining,
  tap focus/activation, focused IME pre-edit/cancel and deterministic
  `gui_core_render_tree_text` checksum). New
  `seed-libs/gui_platform/tests/gui_backend_android_test.sd` covers lifecycle
  refusal/teardown, surface validation, button focus/activation, text focus
  and IME pre-edit/cancel, key dispatch, render pixels and no-window
  fail-closed rendering (`ok`). New
  `seed-apps/seed-garden/tests/android_garden_smoke.sd` builds the real Seed
  Garden board through `gui_core` and routes lifecycle/touch/key/IME through
  `gui_backend_android`, rendering `board=1 score=900 moves=21
  checksum=290078498 pixels=32270 image=174162038 painted=66
  backend_checksum=174162038 ppm=ok`; `tests/android_garden_gate.sd` compiles
  host and `android-arm64` ELF, starts/stops `SEED_ANDROID_AVD`, pushes/runs
  via adb and compares stdout and PPM bytes. On the arm64 `macmini` host both
  `seed-avd-arm64` and `seed-avd-arm64-16k` printed
  `seed-garden-android-garden-gate: ok package=seed-garden abi=arm64-v8a
  arch=aarch64 page_size=4096|16384 image=174162038 pixels=32270 painted=66
  ppm_sha256=2dad77cb8fc1928d0710d20274ecf33ac12fc4befcd384d261422e4d70eacab7
  host_equal=1`. This is a standalone Android ELF slice run via `adb shell`;
  Activity/JNI/SurfaceView integration, Android shared-library private arena
  and `gui_backend_ios` remain open.
- 2026-12-19: Seed Garden mobile MP5 Android arm64 package gate evidence:
  the packaging tool/gate now fall back to `shasum -a 256` and ad-hoc sign
  their compiled helper on macOS, and the gate reports device
  `arch`/`page_size`. On the arm64 `macmini` host with
  `SEED_ANDROID_AVD=seed-avd-arm64` and `SEED_ANDROID_AVD=seed-avd-arm64-16k`
  (each started/stopped from no-device state), the signed arm64-v8a APK
  installed, launched with `lifecycle=resumed` and `surface 1080x2400
  dpi=420`, rejected a tampered APK (`status=1`), reused one test signer
  certificate across repeat builds, force-stopped and uninstalled:
  `seed-garden-android-package-gate: ok package=org.seedlang.seedgarden
  abi=arm64-v8a arch=aarch64 page_size=4096
  apk_sha256=5d8ac247c5395369fabe1315acf4de7bbc14fb87524ead5d8c907fa51eb42c66
  lifecycle=resumed render=ok teardown=absent` and
  `... page_size=16384
  apk_sha256=03b42eeb903179ee88c0e71fd06196aa5cb3ef8f21912894519d50684abde62e
  lifecycle=resumed render=ok teardown=absent`. Production upload
  keys/Play App Signing/store, iOS archive signing and physical-device gates
  remain open.
- 2026-12-19: Seed Garden mobile MP5 Android package gate slice:
  `seed-apps/seed-garden/tools/package_android.sd` builds a native Seed shared
  library (`shared` for x86_64, `shared android-arm64` for arm64-v8a), Java
  `MainActivity` through `javac`/`d8`, `aapt2` link, `jar` payloads and
  `zipalign`, signs with a generated test-only keystore via `apksigner`,
  verifies signature/badging (`org.seedlang.seedgarden/.MainActivity`, minSdk
  24, targetSdk 36, native ABI, no `uses-permission`) and writes
  `seed-garden-android-<abi>.apk`, `.sha256` and
  `seed-garden-android-package.txt` (hashes, signer certificate SHA-256,
  `signing=test-key-only`, `permissions=none`, limits). New
  `tests/android_package_test.sd` compiles the tool, rejects an unsupported
  ABI and tampered APK (`install` status 1), packages twice reusing the same
  test signer certificate (APK bytes not normalized/deterministic), starts
  `seed-avd` when no adb device is online, installs/launches the APK, observes
  `lifecycle event=2 rc=0 visible=1`, `surface 1080x2400 dpi=420` and
  `render built`, then force-stops and uninstalls it. Evidence:
  `seed-garden-android-package-gate: ok package=org.seedlang.seedgarden
  abi=x86_64 apk_sha256=7391d5ba626181417826683e527282cc4f552a3ec6dbf3e55fa62a7393a86f24
  lifecycle=resumed render=ok teardown=absent`. The arm64-v8a build path also
  verified a test-signed APK (`bytes=37350`) without running its emulator
  gate locally. Production upload keys/Play App Signing/store, iOS archive
  signing and physical-device gates remain open.
- 2026-12-19: GUI native UI3b Wayland multi-window gate slice:
  `seed-libs/gui_platform/tests/wayland_headless.c` records xdg_toplevel titles
  and adds title-targeted `focus <title>`, `pointer <title> x y` and
  `resize <title> w h` controls (top-window forms preserved). The Wayland
  `gui_gates.sd wayland` run now executes `multiwindow_gate.sd` with
  `SPROUT_MULTI_RESIZE=1`; focus drives `key a`/`key b` into independently
  focused windows A/B, title-targeted clicks exercise cross-window queueing
  and close lifecycle, and `resize Sprout Multi Window A 500 280` configures
  only A (`RESIZE_OK window_a=500x280 probe_a=482 probe_b_unchanged=8`) although
  B mapped last. Evidence: `PASS: multi-window event routing, focus, queueing
  and close lifecycle`, `linux-sprout-wayland: ok`; X11 regression prints
  `linux-sprout-multiwindow: ok`. Production compositor packaging/evidence
  remains open.
- 2026-12-19: Seed Garden game G5 Linux x86-64 package slice:
  `seed-apps/seed-garden/tests/packaged_game.sd` loads assets relative to
  `/proc/self/exe`, plays level 1 seed 42 via the shared session
  (`outcome=1 moves_played=17 moves_left=7 score=5100 checksum=382344191`),
  renders the final software frame (`frame=529786124`) and releases assets
  (`released=586 loaded=0 assets=0`, exit 0). `tools/package_linux.sd` builds
  a deterministic ustar tar root `seed-garden-linux-x86_64/` (binary 0755,
  package.txt + assets 0644, uid/gid 0, mtime @0, sorted) with `.sha256`
  sidecar; two builds/two package runs produced identical binary
  `5d4a2642...` and tar `8d079658c6004e1b2585ffa96c5637da2406d61763e3cb126ca03e60f83ad72e`
  (`cmp` identical). `tools/install_linux.sd` verifies sidecar SHA-256,
  extracts, checks layout and writes `seed-garden-install.txt`, while
  `uninstall` removes both; tampered artifact fails closed. Installed binary
  run from `/tmp` prints `seed-garden-packaged launch exe_dir=
  /tmp/opencode/g5install/seed-garden-linux-x86_64 root=.../assets ...` and
  exits 0. Headless/software-frame package only; GUI-shim bundling, signing
  and other platform packages remain open.
- 2026-12-19: Seed Garden game G4 assets slice: `seed-apps/seed-garden/assets/`
  adds a strict bounded `seed-garden-assets-v1` manifest (775 bytes), a 48x8
  P3 tile atlas (4148 bytes, CRC `3039157150`), and two original 8-bit mono
  8000 Hz WAVs (`select.wav` 80 samples/CRC `907289535`, `match.wav` 120
  samples/CRC `2285389419`) with explicit provenance strings. `src/assets.sd`
  resolves `/proc/self/exe` → `assets/`, reads beneath the root, validates
  required keys/duplicates/bounds/path safety/provenance/CRC/PPM/WAV chunks,
  exposes atlas/sound accessors and clears all lists in
  `garden_assets_release`. `tests/assets_test.sd` prints `seed-garden-assets:
  ok atlas=48x8/384 sounds=2 samples=200 released=586` and rejects
  missing/bad-header/unknown/duplicate/placeholder-provenance/traversal/
  checksum/oversized/malformed-PPM-WAV/missing-file cases without mutating
  the destination. `tests/assets_demo.sd` packaged beside `assets/` and run
  from a different cwd prints `seed-garden-assets-demo exe_dir=
  /tmp/opencode/garden_pkg root=/tmp/opencode/garden_pkg/assets atlas=48x8/
  384 sounds=2 select=80@8000B8 match=120@8000B8 samples=200
  crc=3039157150` and `seed-garden-assets-demo: ok released=586 loaded=0
  pixels=0 samples=0`. G5 packaging remains open.
- 2026-12-19: Seed Garden game G3 slice (software reference surface + SDL3
  texture golden): `seed-apps/seed-garden/src/frame.sd` adds deterministic
  `GardenFrame` commands (`CLEAR`/`RECT`/`TEXT`, max 512, validated before
  rendering), bounded `GardenSurface` software raster (clipped rects, 8x9
  text, checksum, PPM) with golden checksums `397303309` (initial) and
  `400872832` (after swap), and fail-closed invalid frame/dimension tests
  (`seed-garden-frame: ok initial=397303309 swapped=400872832 commands=71`).
  `src/sdl3_backend.sd` uses the installed SDL3 3.4.22 runtime via FFI
  (`SDL_Init`, hidden window, `software` renderer, RGBA32 texture upload,
  `SDL_RenderTexture`, `SDL_RenderReadPixels`, `SDL_SaveBMP`) with a
  24-bit BMP comparator. `tests/sdl3_golden_test.sd` prints
  `seed-garden-sdl3-golden: ok pixel_equal=1 initial=397303309
  swapped=400872832` and negative checks; GPU-native rect batching and other
  targets remain open with G4/G5.
- 2026-12-19: Seed Garden game G1/G2 slice (headless + X11):
  `seed-apps/seed-garden/src/loop.sd` adds the bounded fixed-step
  `GardenClock` (`garden_clock_advance` caps catch-up, counts dropped time,
  invalid args fail closed), board pixel→cell mapping (`garden_cell_at`,
  gaps/outside rejected), pointer down/up selection and WASD focus +
  Space/Enter select/swap over the shared session. `tests/loop_test.sd`
  prints `seed-garden-loop: ok steps=5 dropped=437 pointer=1>2
  keyboard=1>2 checksum=377731886` and proves rejected drags leave the game
  untouched while pointer/keyboard swaps match `garden_replay`.
  `tests/desktop_demo.sd` opens one real `gui_platform` X11 window, renders
  the board with `gui_platform_window_fill_rect`/`_text_rgb`, and under Xvfb +
  `xdotool` prints `PASS: desktop pointer swap matches headless replay
  first=1 second=2 checksum=377731886` and `PASS: desktop keyboard swap
  matches headless replay first=1 second=2 checksum=377731886`, then exits
  cleanly on `q` (`seed-garden-desktop: ok mode=pointer frames=4 steps=8`,
  `mode=keyboard frames=5 steps=7`). SDL3/G3–G5 remain open.
- 2026-12-19: expanded iOS UIKit accessibility backend slice:
  `ios_garden_lib.sd` extends the shared model to 9 visible widgets with
  list/tab `itemshex`, platform flag, value/platform actions
  (`seed_garden_uikit_action` packs `event<<16|flags`; `action=64` toggles
  the platform view) and `seed_garden_uikit_ime` (text commit/IME pre-edit →
  commit). Host tests cover 9 widgets, tabs, targeted selection, platform
  Off↔On, commit event `4`, IME `çã` 4 bytes, and negatives (`uikit-tree=9/
  checked/disabled/focus/select/tabs/platform/ime`). The app backend builds
  native `UIScrollView` list rows, `UISegmentedControl` tabs, `UISwitch`
  platform view and editable `UITextField`s in addition to buttons/labels;
  the self-check logs `uikit scroll widget=1006 offsetY=16 contentH=98
  boundsH=48`, `action widget=1009 action=select-tab event=8 flags=103`,
  `action widget=1010 action=platform event=0 flags=359`, `uikit edit
  widget=1004 text=Café olá! commitEvent=4`, `uikit ime widget=1004
  preedit=çã commitBytes=4`, with `class=UIScrollView`/`UISegmentedControl`/
  `UISwitch` accessibility lines, `SECRET_LOG_HITS=0`, native control colors
  in the 1206×2622 screenshot, and RGBA checksum `174162038`.
- 2026-12-19: iOS simulator UIKit accessibility backend slice:
  `ios_garden_lib.sd` exports `seed_garden_uikit_tree` (visible non-panel
  `GuiState` widget rows with hex UTF-8 label/value, semantic states/actions,
  bounds and flags) and `seed_garden_uikit_action` (event/flags transitions)
  built on shared `gui_core`; `ios_garden_host.swift` validates 7 widgets
  (hidden/panel omitted), states `3/513/11/139/99/1`, masked password value
  `******` with no `secret`, toggle `checked` (`event=1 flags=23 states=1027`),
  disabled refusal, focus `states=15`, list select wrap `Two→Three→One`, and
  invalid inputs. `ios_garden_app.swift` adds `SeedGardenUIKitBackend: UIView`
  with native `UILabel`/`UIButton`/`UITextField` subviews, mapped
  accessibility identifier/label/value/hint and traits
  `.button/.selected/.notEnabled/.staticText/.header`; real
  `UIButton.sendActions(.touchUpInside)` and `UITextField.becomeFirstResponder`
  drive Seed actions and log `class=UIButton ... value=checked
  traits=button,selected states=1027`, `class=UIButton ... Disabled ...
  traits=button,notEnabled enabled=false states=513`, `class=UITextField
  role=password value=****** states=139`, `value=Three ... states=99` and
  focused text `states=15`. `SECRET_LOG_HITS=0`; the 1206×2622 screenshot
  shows native controls at expected positions/colors (`(28,41,51)` button
  background, `(242,242,242)` text field) while the Seed RGBA checksum stays
  `174162038`. Real VoiceOver speech/focus traversal, IME and full backend
  widget coverage remain open.
- 2026-12-19: portable fail-closed permissions/services model and iOS real
  API integration: `gui_core` adds `GuiPermissions` (`gui_permissions_new/
  count/has/clear`, `gui_permission_get/request/sync/check/encode/load`) with
  bounded 32 services, states `NOT_DETERMINED`/`DENIED`/`AUTHORIZED`/`LIMITED`,
  one-shot request from `NOT_DETERMINED`, host sync, explicit limited opt-in
  in checks, and bounded `seed-permission-v1` snapshots (4096 bytes,
  fail-closed parse preserving destination). `gui_core_test.sd` covers
  positive/denied/limited/capacity/malformed cases and prints `ok`.
  `ios_garden_lib.sd` exports `seed_garden_permission_sync/request/state/
  check` with fail-closed file persistence; `ios_garden_host.swift` prints
  `permissions=2/1` after valid/limited/denied/malformed/reopen checks. The
  UIScene app links `Contacts` and syncs real `CNContactStore.
  authorizationStatus(for: .contacts)`; `simctl privacy reset/grant/revoke
  contacts` yields `notDetermined(0) → authorized(2) check=1 → denied(1)
  check=0 → notDetermined(0)` with matching `contacts=0/2/1` snapshots, and
  a malformed `bad\n` snapshot logs `model=invalid(-1) check=-1 limitedOK=-1`
  without modification before recovering. Simulator `grant contacts-limited`
  reported authorized, so LIMITED is verified by core/dylib/Swift-host tests
  rather than simulator TCC.
- 2026-12-19: iOS simulator UIScene + XCFramework slice:
  `seed-apps/seed-garden/tools/ios_xcframework.sd` (pure Seed, argv-structured)
  runs `xcodebuild -create-xcframework` twice, requires identical output and
  signed input, verifies the `ios-arm64-simulator` slice and stages it into
  the app's `Frameworks` (`ios-xcframework: ok identifier=ios-arm64-simulator
  deterministic=1 sha256=b90f6bcd490b5ac764a1c8cc655dc0f28d52147b38bee1104afe5c545ec299d3`);
  the staged app dylib has the same SHA-256 and logs `source=Frameworks`.
  `SeedGarden.app` now uses `UIApplicationSceneManifest`/`SceneDelegate`:
  `sceneWillConnect role=UIWindowSceneSessionRoleApplication`,
  `sceneWillEnterForeground state=created`, `sceneDidBecomeActive
  state=resumed taps=1 saved=4`; background `sceneWillResignActive
  state=paused`/`sceneDidEnterBackground state=paused`; foreground
  `sceneWillEnterForeground state=paused`/`sceneDidBecomeActive
  state=resumed taps=3 saved=4`; relaunch restores `state loaded count=4
  taps=1 ...`, RGBA checksum `174162038` and screenshot 1206×2622 retain all
  six tile colors plus text/background. Device XCFramework slice, full Xcode
  project/asset staging, permissions/device services and signing remain open.
- 2026-12-19: iOS simulator Seed Garden + UIKit/Swift slice and shared-dylib
  runtime fixes: Mach-O dylibs now emit dyld rebase opcodes for `__DATA`
  pointers, initialize the fixed-base arena/heap and GS desk slot, give each C
  export a private AArch64 prologue/epilogue (internal Seed helper returns stay
  ordinary; Seed stack sits below Darwin's syscall save area), and align the
  bind stream. `ios_garden_smoke.sd` renders the real core + `gui_core` frame
  (`score=900 moves=21 checksum=290078498 image=174162038 pixels=32270`).
  `ios_garden_lib.sd` + `ios_garden_host.swift` cross an owned RGBA buffer
  (`checksum=174162038`, 8 colors, `CGImage` 96×112, lifecycle destroyed,
  rules 900/21/16162, metrics `1060x2224/class0/cols1/gutter21`, persisted
  state `4/7/42/1` with malformed/missing/invalid negatives, reopen +
  missing-symbol negative). `ios_garden_app.swift` installs/launches
  `SeedGarden.app` on the iOS 26.5 simulator, forwards real active/resign
  callbacks (`resumed → paused → resumed`), renders the frame in a
  `UIImageView` (1206×2622 screenshot verified for all six tile colors,
  background and white text), maps real safe areas/scale into `GuiLifecycle`
  + adaptive tokens (`surface=1206x2622 density=489 insets=186,102,0,0
  safe=1206x2334 width_dp=394 class=0 cols=1 gutter=24`) and persists a
  typed `GuiStateStore` snapshot across `simctl terminate`/relaunch
  (`state loaded count=4 taps=1 ...` → active `taps=2 saved=4` → background
  `paused` → foreground `taps=3 saved=4`). Scalar `ios_swift_host` and macOS
  consumer regressions still pass.
- 2026-12-19: Android arm64 JNI validated on the arm64 `macmini` emulator:
  the AArch64 shared writer emits `.dynstr/.dynsym/.hash/.dynamic` section
  headers, page-congruent 16 KiB segments and aligned dynamic tables; JNI
  exports preserve x19-x29, seed the x86-model stack from SP, point MA_GS at
  zeroed data and shuffle AAPCS64 arguments into the x86 register map. The
  Seed Garden activity logs lifecycle/surface/insets/touch (`adb input` tap
  and swipe) and shows `nativeAdd=42`, on both the 4 KiB and the
  `google_apis_ps16k` 16 KiB-page emulators; EditText keyboard/IME input,
  system clipboard and a real Android `Bitmap` view filled pixel-by-pixel
  from the Seed JNI raster (screenshot-verified, tap toggles green-to-red);
  a native `EditText` platform view overlays the raster's marker hole, with
  bounds provided by the Seed shim and native touch/IME input reaching the
  Seed bridge.
- 2026-12-19: iOS simulator shared dylib + Swift bridge: fixed Mach-O
  export-trie lifetime (global List), added `shared-ios-simulator-arm64` and
  AAPCS64 C-entry trampoline for iOS simulator exports; `ios_bridge_lib.sd`
  + `ios_swift_host.swift` run under simulator (`add=42 mul=42 reopen=42
  missing=0`), macOS Seed consumer regression (`mac-seed-lib 42`).
- 2026-12-19: first iOS simulator target: `ios-simulator-arm64` mode emits
  Mach-O arm64 `LC_BUILD_VERSION` platform 7 (iOS simulator, minos 26.0,
  sdk 26.5); `ios_sim_smoke.sd` runs under Xcode 27.3 / iOS 26.5 simulator
  (`sum=55`, file I/O) and `macos-arm64` regression passes.
- 2026-12-19: Android per-node semantic states: heading=1, button states
  (3/7/1027/1537), platform view states from lifecycle/surface/caps + native
  EditText focus (11/15/513), with JNI focus sync and logs; verified on arm64
  16 KiB.
- 2026-12-19: Android platform-view touch fail-closed: disabled/caps=0
  SeedView declines touch so events fall through to the Seed surface and
  native focus clears; verified with visual-touch/touch logs and
  `enabled=false focused=false` on arm64 16 KiB.
- 2026-12-19: Android keyboard/DPAD focus: focusable SeedVisualView,
  `seedPlatformSetFocused` semantic FOCUSED bit, ENTER/DPAD_CENTER/SPACE
  accessibility click activation, disabled focus false, and
  AccessibilityManager event guards; verified on arm64 16 KiB.
- 2026-12-19: Checkable button state: `gui_core_widget_set_checkable/
  is_checkable/set_checked/is_checked`, activation toggles checked and
  `GUI_SEMANTIC_STATE_CHECKED=1024` in states/snapshot; Android shim logs
  states 1027/1537 and accessibility Button exposes `checkable/checked`.
- 2026-12-19: Android platform-view capabilities on the real host: scalar
  shim exports caps/handle and a raster toggle; caps=0 disables the EditText
  and blocks typing, caps=7 restores editing/accessibility, verified on arm64
  16 KiB.
- 2026-12-19: Android multi-key state persistence: snapshot now stores
  `button` int, `enabled` bool, `taps` int counter and `text` hex UTF-8
  (<=1024 bytes, strict round-trip validation); restored
  `button=1 enabled=0 taps=1` after `force-stop`, advanced `taps=2`, and
  restored typed `xyz` text (`textLen=36`) in the arm64 16 KiB emulator.
- 2026-12-19: Android raster Unicode/style heading: UTF-8 `CAFÉ olá` with
  Latin-1 `É`/`á` glyphs, bold underline for `CAFÉ`, normal light-blue `olá`,
  gray disabled styling and accessible text `CAFÉ olá`; `NoActionBar` theme
  fixes edge-to-edge overlap, verified by pixels/uiautomator on arm64 16 KiB.
- 2026-12-19: Android host state persistence: `seed-state-v1` snapshot in
  app-private `files/seed-state.snap` saved on pause/stop and restored
  fail-closed on resume via `seedPlatformSetButtonState`/`SetEnabled`;
  verified across `am force-stop` + relaunch on arm64 16 KiB.
- 2026-12-19: File persistence for `GuiStateStore`: `gui_state_file_save/load`
  in `gui_native_bridge` (bounded path/snapshot, `std.os` file I/O) plus
  `native_bridge_state_save/load` wrappers; cross-platform
  `state_store_persist_test.sd` passed on x86-64, `linux-arm64`, macOS arm64
  and Windows.
- 2026-12-19: linux-arm64 runtime fix: `stat`/`read_dir` read `st_mode` at
  AArch64 offset 16 instead of x86-64 offset 24, restoring file/directory kind
  detection; `linux-arm64-corpus` 372/0.
- 2026-12-19: `GuiStateStore` deterministic persistence:
  `gui_state_store_encode`/`load` (`seed-state-v1`, hex keys/text,
  fail-closed validation and atomic replacement), tested on x86-64 and
  `linux-arm64`.
- 2026-12-19: Bounded typed application state slots in `gui_core`:
  `GuiStateStore` (`int`/`bool`/UTF-8 `text`, type-checked getters, overwrite,
  remove/clear, 64-entry/1..64-byte-key/1024-byte-text limits), tested on
  x86-64 and `linux-arm64`.
- 2026-12-19: UTF-8/Latin-1 software text in `gui_core`: 41 PSF-derived
  Latin-1 glyphs, UTF-8 decoding with per-sequence emoji fallback, tested on
  x86-64 and `linux-arm64`.
- 2026-12-19: Android native platform view tied to enabled/lifecycle:
  `seedPlatformLifecycleState` + `applyPlatformViewState` enable/disable the
  EditText with surface state/resume and log transitions, verified by
  `uiautomator dump`, blocked/allowed typing and Home/resume on arm64 16 KiB.
- 2026-12-19: MF4 mobile platform-view lifecycle forwarding:
  `GuiMobileFrame.lifecycle_event` plus
  `gui_mobile_platform_view_lifecycle` gated on `GUI_PV_CAP_LIFECYCLE`,
  tested on x86-64 and `linux-arm64`.
- 2026-12-19: Android scalar shim/host enabled state: raster toggle control,
  gray disabled button, ignored taps, `seedPlatformIsEnabled`/
  `seedPlatformSemanticStates` (3 enabled / 513 disabled), accessibility node
  `enabled=false clickable=false`, verified on arm64 16 KiB emulator.
- 2026-12-19: Disabled widgets are skipped by `gui_core_widget_at` hit
  testing and mobile touch frames fall through to the enabled widget beneath;
  covered by `gui_core_test` and `gui_mobile_test` on x86-64/linux-arm64.
- 2026-12-19: Native disabled rendering/input for Linux/macOS: portable
  backend desaturates disabled backgrounds/text, ignores disabled click/key
  input, maps disabled flags to AT-SPI state/macOS accessibility, with a
  disabled/re-enabled pixel golden in `portable_gate.sd`.
- 2026-12-19: Sprout wrappers `gui_widget_set_enabled`/`is_enabled`/
  `semantic_states` across portable (Linux/macOS) and Windows backends (native
  `EnableWindow` via `sprout_win32.dll`), covered by `portable_gate.sd`.
- 2026-12-19: MF2/MF3 widget enabled/disabled state in `gui_core`:
  `gui_core_widget_set_enabled`/`is_enabled`, focus clearing, semantic action
  suppression, `GUI_SEMANTIC_STATE_DISABLED` and fail-closed activation/
  commit/selection, tested on x86-64 and `linux-arm64`.
- 2026-12-19: MF4 platform-view bounds sync: attach caches widget geometry and
  `gui_core_platform_view_sync_bounds` reports move/resize changes with
  fail-closed unmark/detach checks, tested on x86-64 and `linux-arm64`.
- 2026-12-19: Android real accessibility tree: `SeedVisualView` exposes an
  `AccessibilityNodeProvider` (surface, heading, clickable button off/on)
  alongside the native `EditText`; verified with `uiautomator dump` on the
  arm64 16 KiB emulator and off→on state transition after a tap.
- 2026-12-19: MF4 mobile platform-view frame bridge: `gui_mobile_platform_
  view_touch/cancel` resolve native handles for forwarded touches and
  resize/pause cancels via the typed host registry, tested on x86-64 and
  `linux-arm64`.
- 2026-12-19: MF4 typed platform-view host registry in `gui_core`:
  attach/detach/query with capability bits, 32-entry bound, fail-closed touch
  forwarding returning the native handle, tested on x86-64 and `linux-arm64`.
- 2026-12-19: MF3 semantic action execution in `gui_core`:
  `gui_core_widget_perform_action` for FOCUS/ACTIVATE/SELECT with action-bit
  validation, events and fail-closed payload/invalid cases, tested on x86-64
  and `linux-arm64`.
- 2026-12-19: MF3 semantic accessibility state bitmask in `gui_core`:
  `gui_core_widget_semantic_states` plus `states=` in the semantic snapshot,
  tested on x86-64 and `linux-arm64`.
- 2026-12-19: MF3 adaptive style tokens in `gui_core`:
  `gui_style_dp_to_px`/`sp_to_px`, width size classes (600/840 dp
  breakpoints), responsive columns and 8/12/16 dp gutters, with validation,
  tested on x86-64 and `linux-arm64`.
- 2026-12-19: MF3 localization catalog in `gui_core`: `gui_localizer_new/
  set/get/count/default` with exact/base/default/default-base fallback,
  bounded entries and validation, tested on x86-64 and `linux-arm64`.
- 2026-12-19: MF2 component activation and text commit transitions in
  `gui_core`: `gui_core_widget_activate` (BUTTON_CLICK / LIST_ACTIVATE with
  validation) and `gui_core_widget_commit_text` (TEXT_CHANGED only on change,
  read-only/hidden guards), tested on x86-64 and `linux-arm64`.
- 2026-12-19: MF2 list/tabs selection transitions in `gui_core`:
  `gui_core_list_select_next/prev` with wrap/clamp, first/last entry from an
  unselected list, `GUI_EVENT_LIST_SELECTION` per changed selection and error
  paths, tested on x86-64 and `linux-arm64`.
- 2026-12-19: MF2 navigation history in `gui_core`: `gui_nav_*` bounded stack
  with push/back/forward, redo truncation, per-route restorable focus and
  validation (depth 32, route 1..256 bytes), tested on x86-64 and
  `linux-arm64`.
- 2026-12-19: MF2 directional focus navigation in `gui_core`:
  `gui_core_focus_move` with geometry-scored nearest candidate in
  up/down/left/right, hidden/non-focusable filtering and boundary cases,
  tested on x86-64 and `linux-arm64`.
- 2026-12-19: MF2 deterministic property animation in `gui_core`:
  `gui_animation_new/reset/advance/done/progress/ease/value` (frame-driven
  integer tween, linear/quadratic easings, clamping and reverse targets),
  tested on x86-64 and `linux-arm64`.
- 2026-12-19: embedded 8x9 ASCII bitmap font in `gui_core`
  (`gui_font_row`, `gui_canvas_draw_text`, `gui_core_render_tree_text`):
  clipped text with newlines, password text suppressed, tested on x86-64 and
  `linux-arm64`.
- 2026-12-19: deterministic software surface in `gui_core`: `gui_canvas_*`
  (clear, clipped rectangle fill, pixel read) and `gui_core_render_tree`
  (visible widgets in paint order, platform-view marker color), tested on
  x86-64 and `linux-arm64`.
- 2026-12-19: mobile platform-view input capture: DOWN captures the pointer,
  moves/UP forward local coordinates to the same widget, and pause/resize
  report a cancel record; `gui_core_display_list` lists visible widgets with
  paint order and platform markers.
- 2026-12-19: pure Seed Android `gui_platform` shim (`android.sd`, no C):
  lifecycle state machine, bounded event queue, touch/key/IME events and
  clipboard, tested headless on x86-64 and `linux-arm64`; a scalar pure Seed
  JNI bridge in Seed Garden's Android activity runs on the x86_64 emulator.
- 2026-12-19: `android-arm64` target mode: reuses the `linux-arm64` AArch64 ELF
  backend and selects the bionic `/system/bin/linker64` interpreter for
  dynamic images. A static Seed program runs under `qemu-aarch64`; running the
  dynamic image needs an Android arm64 system image, and 16 KiB segment
  alignment: the AArch64 writers align segment offsets/`p_align` to 16 KiB
  when `android-arm64` is selected (code stays at `MA_CODE_OFF`); `linux-arm64`
  keeps 4 KiB.
- 2026-12-19: `linux-arm64` target mode: the x86-64 walker and arm64
  instruction translator emit a static AArch64 ELF with the Linux generic
  syscall table, keeping the Linux entry stub (the kernel's argc/argv stack)
  and the x86-model stack register. `make linux-arm64-corpus` runs the shared
  native corpus runner through `qemu-aarch64`: the full corpus passes
  (`pass=372 fail=0 skip=0`, 91 positives, 235 refusals, 22 runtime failures)
  after arm64 `clone` argument ordering, the child stack handoff, `exit`
  (thread) vs `exit_group` and the thread-safe register stash were fixed.
  `shared linux-arm64` writes an ET_DYN AArch64 object with `.dynsym`,
  `.dynstr`, SysV hash, `.dynamic`/`DT_SONAME` and export values mapped to
  arm64 code offsets; the system loader under `qemu-aarch64` loads it and
  `dlsym` resolves every export (calling exported functions from the C host
  needs the Seed runtime's `MA_GS` setup, delivered with the dynamic
  executable slice). The dynamic executable writer emits PT_INTERP,
  DT_NEEDED and R_AARCH64_GLOB_DAT; a SEEDLIB marker in the shared object's
  table segment lets the FFI keep the Seed stack convention for Seed .so
  libraries. A Seed app calling `seed_add` from `libmath.so` prints `42` under
  `qemu-aarch64` with the glibc aarch64 sysroot.

## [0.1.8-alpha] - 2026-12-16

### Added

- 2026-12-12: `process_capture2` captures stdout and stderr separately with
  byte caps and truncation reporting; `isatty`, `term_width` and
  `read_password` builtins; `eprint` writes to stderr without a newline.
- 2026-12-13: `clock_monotonic_us` adds a microsecond monotonic clock.
- 2026-12-13: runtime ownership fixes: scope scans rewind to the topmost live
  block, aggregate returns through calls and wrappers adopt and release their
  heap block, and materialised slice/bytes descriptors are dead-marked after
  adoption. `arena_used()` reports the current desk's carved bytes.
- 2026-12-15: stricter documentation, surface, target-ABI, link and vendor
  gates; the macOS library gates use the prebuilt compiler and a deeper
  `seed0` stack for the larger suite cases.
- 2026-12-12..15: `seed-libs` compatibility commit `e940348` adds the
  ever-growing library suite: streaming HTTP/1.1 and deferred large proxy
  responses, HTTP/2 and HTTP/3, QUIC, ML-KEM/X25519MLKEM768, ACME, Brotli,
  Zstd, WebSocket, HTTP cache, rate limiting, terminal policy and the expanded
  catalog (68 packages).

### Changed

- macOS arm64/x86-64: translate `dup`/`dup2` and socket option syscalls,
  repair the arm64 FFI bind-table ordering and `libatomic` mapping, use
  portable byte-copy fallbacks with safe `io_macos` pointer offsets, align
  the macOS x86-64 stack around libc/ioctl calls and bound the `capture2` poll
  loop.
- Windows: fix `capture2` stream encoding, stack arguments, register moves and
  `lea` targets; resolve `PATH` entries with native separators and `.exe`
  retries. The Windows library runner skips platform-limited experimental
  packages by name instead of reporting failures.
- Site/release tooling: `seed_sync_docs` and `seed_generate_llms` accept
  `--site-root`, and `seed_generate_libs` writes the site catalog by default;
  the site data, generated docs and version references track the release.
- CI remains the local operator lab only; no hosted GitHub workflow is
  shipped.

### Fixed

- Linux x86-64, Windows and macOS runtime regressions found by the lab:
  aggregate-return leaks in loops, slice/bytes lifetime bugs, macOS `capture2`
  hangs, macOS `io` byte-copy fallbacks and missing deferred-proxy descriptors.
- Documentation and site metadata now match the current macOS support matrix,
  release version and `seed-libs` catalog.

### Known limitations

- Artifacts are **unsigned**. Windows SmartScreen may warn and a machine-wide
  install is refused until a trusted certificate is configured; see
  `docs/CODE_SIGNING.md`.
- Linux x86-64 is the reference target. Windows x86-64 and macOS arm64/x86-64
  are supported subsets with documented gaps: Windows skips platform-limited
  packages and the quick gate does not cover the ELF-shaped corpus; macOS arm64
  tasks are cooperative; the Intel macOS host has two physical cores and full
  corpus timing depends on the host.
- Linux arm64, Android and iOS remain planned; there is no compatibility or
  support promise beyond the alpha.

## [0.1.7-alpha] - 2026-12-11

### Added

- 2026-12-10: `seed_project` enforces `seed.toml` `system_requires`
  (project and direct dependencies) before `build`/`run`/`test`/`check` and
  `pkg verify`/`install`, failing with the install hint for the managers we
  know; `SEED_SYSREQ=warn|off` opts out. The probe mirrors the compiler's
  libsodium SONAME map, so any `libsodium.so.N` satisfies the declared
  `libsodium.so.23`.
- 2026-12-10: vendor gate — `vendor.sd --check` (revisions and per-file
  hashes against seed-libs) runs in `gates-smoke`; the vendored tool copies
  are regenerated.
- 2026-12-10: nightly CI job runs `gates-broad` (triage first); Windows
  skips and the macOS gate split are documented in the workflow.
- 2026-12-10: FFI SONAME map — a binary naming `libsodium.so.23` records
  the major the build host provides (default Linux ELF on a Linux host
  only; cross builds and other targets keep the declared name; the choice
  is printed). Verified on a host shipping `libsodium.so.26`.

### Changed

- 2026-12-11: repository layout: gate programs moved from `tools/seed/` to
  `tests/gates/`, maintainer release jobs to `scripts/release/`, and the
  comparative/LLM/devtime harnesses to the sibling `seed-bench` tree;
  `tools/seed/` keeps only the shipped product and the vendored libraries.
- 2026-12-10: `seed_generate_libs` refuses a directory with sources and no
  `seed.toml` (ed25519 had shipped invisible to the catalog).
- 2026-12-10: seed-libs `json`: `json_parse_into` is the safe default
  (validates, returns `Result`); the die contract moved to
  `json_parse_into_fatal`; `i18n_message` degrades to the readable key on a
  malformed catalog.
- 2026-12-10: seed-libs `toml` accepts the `[package] system_requires`
  list value again (the support lived only in a stale vendored copy, and
  the installed `seed deps` refused every manifest that declared it).
- 2026-12-10: `make -C seed-lang libs` runs the seed-libs suite again (it
  looked for the removed `run-tests.sh` and silently skipped); the Makefile
  replaced 83 copy-pasted tool rules with one pattern rule (1041 -> 558
  lines).
- `compiler/checker.sd` and `compiler/runtime.sd` split by job into
  `ck_*.sd`, `rt_*.sd`, `emit_boot_image.sd`, `ffi_image.sd` and
  `compile_driver.sd` (82 helpers became `pub` across the new module
  boundary). Corpus goldens unchanged; self-host fixed point holds.
- Boot MMIO window is best-effort on hosted targets (bare metal keeps the
  hard failure): programs using `peek`/`poke` no longer abort on kernels
  with `mmap_min_addr` above 0x1000. One bootstrap corpus golden
  re-recorded (`06_unsafe_mmio`).
- Project build publish is temp-file + rename, so rebuilding over a
  running binary no longer fails with ETXTBSY.
- Removed the Hugo site tree (`site/`) and its workflow by maintainer
  decision; the canonical site is the workspace Seed server. Site
  generator tools remain for that server.
- `seed-libs`: the nine Postgres variant packages merged into `postgres`
  (`postgres_ffi`, `pg_migrations`, `pg_migrations_libpq` modules),
  `web_auth` (Postgres adapters) and `web_framework` (module migrations);
  catalog completed to 58 packages.

### Known defects

- (resolved 2026-12-10) the json index walk (`json_object_key`/
  `json_object_at`) over a doc parsed from a runtime-built string corrupted
  later ref-param reads on that doc (misread header fields; an epoch read
  returned garbage). Root cause: `string_from_bytes` emission never
  initialized the char refcount at `[chars-8]` (every other string producer
  writes 1), so the first slice drop in a scan loop decs it to 0 and the
  release poison zeroes the first 16 chars of the source — the header's
  first key. Fixed in `cg_expr`; regression example
  `93_string_from_bytes_slice` (fails on the pre-fix compiler). Same audit
  found the Windows `try_read_file_beneath` emitting the read byte count
  (r12) as string owner instead of the content buffer (r14); fixed in
  `rt_fs` (untestable on this Linux host, by inspection against the Linux
  and macOS twins). Contained in seed-libs `web_auth_oidc` by using
  `json_object_get` presence checks everywhere; the faithful repro in
  `web_auth_oidc/tests/repro_verify_refusal.sd` now passes and can join
  the suite. The parked `web_auth_oidc_config` test segfaulted on a
  second, distinct bug: `emit_struct_lit_heap` stored only the address
  word of a nested struct field instead of copying its words inline, so
  any by-value return of a struct with a nested struct field read
  garbage (regression `94_struct_nested_return`); fixed with the same
  `emit_struct_copy` recursion the frame path uses, and the package is
  admitted to seed-libs `tests/units.txt`.
- (resolved 2026-12-10) `seed0-diff` had 94 corpus ELF-sha divergences
  against the goldens recorded at `223e50d` (the 2026-12-09 compiler
  commits changed the emitted code; verified pre-existing at `8fe2d2c`).
  Re-recorded with review: 94 `.sha` changed, zero `.out`/`.err`/`.rc`/
  `.file` changes, `seed0-diff: fails=0`. The nightly broad matrix (3m34s
  locally, JOBS=4) stays the triage hook.


- Target-ABI modules as virtual imports: `import "std.os";` /
  `"std.isa"` / `"std.bare"` enable that module's names (44 in
  `spec/target-abi.txt`); calling one without the import is now a check
  error naming the module to add. The stage-0 interpreter accepts the
  imports as no-ops. New negative case `target_name_no_import`.
- `[package] system_requires = [...]` in `seed.toml`: SONAMEs a package's
  binaries load (both manifest parsers accept and validate the list).
- Comparative benchmark harness restored in-tree
  (`experiments/comparative/`, `make bench-compare`) from the pre-split
  tree, adapted to the `seedbuild.sd` toolchain. A full 72-row run passed
  with all negative controls; the 2026-12-01 record stays current until a
  clean-worktree `--write-doc` run replaces it.
- `seed-libs` gained its own CI workflow (tests + catalog completeness).

### Fixed

- `compiler-control` gate referenced the retired
  `tests/compiler/run.sh`; it now drives the Seed corpus runner with the
  `gate_failure` fixture.
- Doc gates now also catch prose/count drift they previously missed
  (generics/closures in the implemented subset, README surface counts).

## [0.1.6-alpha] - 2026-12-09

### Added

- `tools/seed/concept_budget.sd`: the concept-budget gate in Seed, replacing
  `tools/concept_budget.sh`. `make budget` builds the toolchain and runs it
  through `seed run`; the output and exit codes match the shell twin for both
  the success and the over-budget path, on Linux, macOS arm64 and Windows.
- `tools/seed/surface_audit.sd`: the target-ABI consumer audit, replacing
  `tools/surface_audit.sh`; `make surface-audit` runs it with `--strict`.
  Differential matches the shell on Linux (with and without `SEED_LIBS`) and on
  Windows.
- `tools/seed/surface_coverage.sd`: every safe builtin must be used by an
  executed program or a bare-metal case; replaces `tools/surface_coverage.sh`
  and runs from `make surface-coverage`. Differential matches on Linux, macOS
  arm64 and Windows, including the missing-name failure path.
- `tools/seed/doc_consistency.sd`: the normative docs gate (LANGUAGE §10,
  grammar, §7.1 builtin table and compiler corpora) with the seven mutation controls;
  replaces `tools/doc_consistency.sh` and runs from `make docs`. Its output
  matches the shell on success and on a surface-count failure.
- `tests/test_compiler_gate.sd`: the compiler negative control is now Seed; it runs the
  corpus through `/bin/bash`, captures stdout and the exit status, and checks
  the exact failure diagnostic. Replaces `tests/test_compiler_gate.sh`; `make
  compiler-control` is green.
- `tools/seed/seedbuild.sd`: the build/cache driver is now Seed. `seed0`
  interprets it on the cold path (cc -> seed0 -> S1) and `seedc` compiles it on
  the warm path; the compiler/artifact cache, closure snapshots, corruption
  checks, symlink refusal and concurrent builds are preserved. The cold and
  warm outputs are byte-identical, `make seedbuild` is green, and
  `tools/seedbuild.sh` is removed. `seed0` gained `process_run`,
  `process_capture` and `env` for the cold path.
- Script mode: `seed run FILE.sd [args...]` and `seed FILE.sd` compile a
  standalone `.sd` into the seed binary cache and exec it; a `#!` line is
  skipped by the lexer without shifting diagnostics. Linux (`seed_run.sh`) and
  Windows (`seed_run.ps1`) share the content-addressed cache, the 24h idle TTL,
  `seed cache stat|clean` and the concurrency lock.
- `read_line()` (fd 0, LF/CRLF, empty at EOF) and `eprintln(string)` (fd 2) as
  runtime builtins; `env(name)` on all three targets (envp on POSIX and macOS
  arm64; `GetEnvironmentVariableW` plus UTF-8 conversion on Windows).
- `cwd()` and `chdir(path)` on Linux, macOS arm64 and Windows: the getcwd
  syscall/libSystem function and Win32 `GetCurrentDirectoryW`/
  `SetCurrentDirectoryW`; the scripting suites check a round trip and a failing
  `chdir`.
- Mutable filesystem: `mkdir`, `remove` (file, then empty directory),
  `rename(old, new)` and `stat` (-1 missing, 0 file, 1 directory, 2 other) on
  Linux, macOS arm64 and Windows; `tests/scripting/fs.sd` covers create, rename,
  remove, re-create and the missing stat.
- Process execution on Linux, macOS arm64 and Windows: `process_run(argv)`
  (inherited stdio, exit code), `process_capture(argv)` (stdout) and
  `process_status()`. Linux uses `fork`/`execve`/`pipe`/`wait4`; macOS calls
  `posix_spawn` with `posix_spawn_file_actions` and `waitpid` (the fork path
  duplicated the child in the translated runtime); Windows uses `CreateProcessA`
  with an ANSI command line, `CreatePipe`/`STARTUPINFOA` for capture, and
  `GetExitCodeProcess`. The Windows command line quotes only arguments that
  need it, so `cmd.exe /c "..."` works. `tests/scripting/process.sd` and
  `process_win.sd` cover capture, a non-zero exit and a missing binary.
- `process_run_timeout(argv, ms)`: a POSIX child that outlives the deadline is
  killed with SIGKILL after 10 ms polling; Windows uses `WaitForSingleObject`
  plus `TerminateProcess`. The timeout status and return value are 124.
- Cache hardening: the script cache refuses symlinks/junctions, enforces
  `SEED_SCRIPT_MAX_BYTES` with LRU eviction while keeping the running binary,
  records hits/misses/compiles in `.stats`, and supports
  `seed run --clear-cache`.
- POSIX signal coverage: a child inherits the parent's process group, so the
  terminal's SIGINT/SIGTERM reaches both; the suite verifies the parent exits
  130/143 and the child is gone. Wait statuses now fold signal deaths as
  128+signal (including timeout paths). Windows console Ctrl-C is inherited;
  `TerminateProcess` remains the kill primitive covered by the timeout test.
- `tests/scripting/` with `run.sh` (34 checks) and `run.ps1` (26 checks),
  green on Linux, Windows (PowerShell 5.1) and macOS arm64, including a
  Unicode directory and a BOM+CRLF source.
- `sdrun.cmd` and a launcher that falls back to Windows PowerShell 5.1 when
  pwsh is absent.
- `make toolchain CC=clang` on macOS arm64 now emits a native Mach-O `seedc`
  (and `seedc-self`) instead of only the cross ELF artifact.
- Nested containers: `List[List[T]]` (rows move into the outer list, reads
  deep-copy, `grid[i][j] = x` writes in place) and `Map[string,List[T]]`
  through a per-map value store (`set` moves, `get`/`m[k]` copies, drop is
  recursive).
- `bytes` fields in structs and resources: two words, deep copy on
  construction and `let c = s.b`, release on scope exit; field assignment and
  whole-struct copies are still refused.
- Import resolution by target: `import "a/b.sd"` tries `a/b/<target>.sd`
  (`linux`, `windows`, `macos`, `bare`) before `a/b.sd`, with target/tried-path
  diagnostics and an ambiguity refusal.
- `import "a/b.sd" as alias` and `alias.pub_fn(args)`; `pub` is enforced for
  qualified calls, and the default alias is the file stem.
- `for k, v in Map[string,int]` yields the value in insertion order.
- `file_exists(path)` (safe builtins 26 -> 27), used by the import resolver and
  emitted only when called.

### Changed

- The full `process_*` family now works on macOS x86-64: `process_run`,
  `process_status`, `process_capture` (redirects fd 1 with `dup`/`dup2` around
  `posix_spawn`) and `process_run_timeout` (polls `waitpid`, sleeps with
  `usleep`, kills through libSystem). `file_exists` registers the `stat` FFI
  import on macOS, which unblocks the arm64 cold toolchain.
- The arm64 backend translates the `ud2` trap, so the named function-value
  dispatch (E4.1) and the inline closure expansion (E5.1) now run on macOS
  arm64; the intersections gate no longer skips `function_value`.
- macOS x86-64 tasks use a per-thread stack floor: `desk_get` returns the
  thread's `{desk, floor}` pair, so `spawn` and `parallel for` no longer panic
  at their first call. The x86-64 smoke gate is green including its tasks arm.
- `args()` carries up to 64 elements on every target (was 4): a loop in the
  POSIX entry stub and a raised cap in the Windows decoder; the task pool offset
  moves to 4096 to make room for the argv descriptors.
- The installed `seed FILE.sd` now runs the script instead of leaving a binary
  next to the source; `-o OUT` keeps compile-only behavior.
- `seed_project.ps1`/`seed_wrapper.ps1` run under Windows PowerShell 5.1 as
  well as pwsh 7 for script mode.
- `path_norm` slices import paths at separators instead of one byte at a time,
  so a script under a Unicode directory (`dir ç/`) compiles.
- `for-in` refuses mutation of the container it walks (`push`, `pop`,
  `remove_at`, `set`, `l[i] = x`, assignment); reads with `get`/`m[k]` stay
  valid.
- A loop that moves a value and rebinds it (`push(ref rows, row); row =
  List[T]();`) is accepted; the join now checks live moves instead of the raw
  move ledger, so CSV/JSON row builders work. Moving without rebinding still
  fails.
- `Map[string,List[string]]` reads use the correct two-word element tag and
  stride; `examples/91_csv.sd` adds the executed CSV adoption case (rows,
  indexed reads, map of rows, `mem_live` baseline).
- `examples/92_json.sd` adds the executed JSON-shaped case: a matrix parsed
  into `List[List[int]]` through a `ref` parameter, deep-copy row reads, and an
  object parsed into `Map[string,List[int]]`. `ref List[List[T]]` parameters now
  carry the correct element tag/stride (they previously failed in codegen with
  `unknown struct 'List[int]'`).
- `List[List[T]]` can now be returned by value (`let g = make_grid()`), with the
  outer descriptor transferred and released normally. `value_at` over a
  `Map[string,List[T]]` now materializes a deep copy of the row; returning such
  a Map by value is refused with a diagnostic that says to use `ref`.
- `for k, v in Map[string,List[T]]` yields the key and a deep copy of the row,
  in insertion order. The row binding is one owned list reused across
  iterations and released at loop exit, so `break`/`continue` do not leak;
  copying the Map by value is still refused, and the diagnostic points at the
  supported deep-copy idiom `for k, v in m { set(ref copy, k, v); }`.
- HTTP adoption gate: `tests/http_adoption/server.sd` imports the HTTP library
  with an alias, builds the body from `List[List[int]]` and
  `Map[string,List[int]]`, and serves one loopback response (`{"sum":13}`).
  `tests/http_adoption.sh` runs it in `gates-broad`/`gates-broad-macos`, and
  `tests/http_adoption.ps1` in the Windows gates. The macOS broad gate also
  gained a small `timeout(1)` shim and skips the x86-only function-value/
  closure intersection cases on arm64.
- The E3/E4/E5 pilots were measured and the subsets frozen: no pilot reaches
  the 20% reduction gate, so E4.2/E5.2/E3.5 do not start without a concrete
  consumer.

## [0.1.5-alpha] - 2026-12-02

### Added

- `clock_epoch_ms()` builtin: Unix epoch milliseconds from the host wall clock.
  Linux and macOS use `CLOCK_REALTIME`; Windows uses `GetSystemTimeAsFileTime`
  through the target service funnel. Unlike `clock_monotonic_ms`, the value
  survives process restarts and is comparable across machines, so grants and
  audit timestamps no longer fall back to a per-boot monotonic clock.
- Darwin arm64 `sendto` mapping in the runtime, so `net_try_write` and the HTTP
  server work on macOS arm64.
- macOS arm64 library resolution for SQLite (`/usr/lib/libsqlite3.dylib`) and
  Homebrew libpq (`/opt/homebrew/opt/libpq/lib/libpq.5.dylib`).
- `sleep_ms(ms)` target builtin: sleeps through `nanosleep` on Linux/macOS
  and `Sleep` on Windows, so long-running hosts no longer need a busy wait.
- `spec/target-abi.txt` records `std.os clock_epoch_ms` and `std.os sleep_ms`;
  the target ABI count is now 37.

### Changed

- `seed-libs/net` resolves `localhost` and other hostnames through the system
  hosts file on Windows and macOS and supports explicit resolver lists on every
  target.

## [0.1.4-alpha] - 2026-12-01

### Added

- Target-specific FFI library mappings for the database clients:
  `libsqlite3.so.0` resolves to `winsqlite3.dll` on Windows and
  `/usr/lib/libsqlite3.dylib` on macOS arm64; `libpq.so.5` resolves to
  `libpq.dll` on Windows and Homebrew's `libpq.5.dylib` on macOS. One
  `seed-libs` source can now load the SQLite and optional PostgreSQL FFI
  drivers on all three targets.
- The `seed-libs` catalog and site now describe 30 packages, including the
  native `mysql` and `postgres` protocol clients, `sqlite`, the shared `db`
  package and the optional `postgres_ffi` fallback. The matrix is 30 Linux /
  30 macOS / 21 Windows packages.

### Changed

- The Windows and macOS library mappings are part of the compiler rather than
  a per-platform copy of each driver; no language surface or builtin changed.

## [0.1.3-alpha] - 2026-12-01

### Added

- A UTF-8 BOM at the start of a source file is skipped by both the self-hosted
  lexer and the C stage-0 lexer, so Windows editors that write a BOM no longer
  produce a misleading `line 1: expected 'fn'`.
- Syntax and checker diagnostics carry a line and column. Examples:
  `seedc: line 3, column 11: expected expression` and
  `seedc: check: line 2, column 16: let int requires int in 'main'`.
  The checker covers undefined variables, let/type mismatches, string/operator
  mismatches, undefined calls, argument counts, unknown struct/field/variant
  and unsafe-call errors.
## [0.1.2-alpha] - 2026-12-01

### Added

- Portable toolchain artifacts for Linux x86-64 and Windows x86-64:
  `seed-0.1.2-alpha-linux-x86_64.tar.gz` and
  `seed-0.1.2-alpha-windows-x86_64.zip`, each with the compiler, the `seed`
  wrapper, the stage-0 interpreter, docs, examples and spec.
- `release.json` and `SHA256SUMS` generated by `tools/release_manifest.ps1`;
  each artifact records its target, commit, compiler version and a
  `hello, world` smoke result.
- Windows quickstart (`docs/WINDOWS.md`) with both the release path (no C
  compiler needed) and the from-source path (MinGW-w64), plus the PowerShell
  5.1 launcher and UTF-8 BOM troubleshooting.

### Changed

- Quickstart commands now name the real output path:
  `seed .\examples\01_hello.sd -o .\hello.exe`.
- `docs/START_HERE.md` matches the current surface (25 safe / 7 unsafe
  builtins, 90 examples, version 0.1.2-alpha) and documents the supported way
  to use a `seed-libs` package in a project: vendor it under `src/deps`.
- `docs/TOOLS.md` no longer claims the project workflow is Linux-only.
- README hello sample prints `hello, world`, matching `examples/01_hello.sd`.

### Known limitations

- Artifacts are **unsigned**. Windows SmartScreen may warn and a machine-wide
  install is refused until a trusted certificate is configured; see
  `docs/CODE_SIGNING.md`.
- The package workflow has no registry or `seed pkg add`; dependencies are
  local paths under the project.
- macOS arm64 remains a tested slice, not a full release target.
- The release is alpha: no compatibility or support commitment is implied.
