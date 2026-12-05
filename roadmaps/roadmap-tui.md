# TUI roadmap — full-screen terminal apps

Status: conditional · Baseline: `0.1.5-alpha` · Depends on the CLI policy
(`terminal`/`command`) and terminal primitives exposed through the library/FFI
boundary.

The old TUI roadmap shipped a mature Grove stack on macOS AArch64. The current
repository has no `grove`, no generics and no closures, so this version starts
again with a smaller architecture: one safe session, a byte-oriented input
parser, a cell surface, allocation-free layout, explicit widget state and
deterministic tests. Linux x86-64 is the first target; Windows and macOS follow
only as tested slices.

## Objective

Enable real interactive terminal applications without leaving the terminal
broken, busy-looping or scattering ANSI strings through app logic. The stack
must be usable by `seed-commander` (`roadmap-sc.md`) and a small demo, and
testable without a human terminal.

## Layering

| Layer | Responsibility |
|---|---|
| `terminal` | TTY detection, width, color policy (`NO_COLOR`, 8/256/truecolor), stdout/stderr helpers |
| `tui_core` | session (raw mode, alt screen, restore), event loop, command enum |
| `tui_input` | incremental parser for keys, resize, mouse, bracketed paste |
| `tui_surface` | `Cell`, `Style`, `Surface`, clipping, diff, ANSI render |
| `tui_layout` | `Rect`, split, fixed/percent/fill constraints, viewport |
| `tui_widgets` | list, table, text input, textarea, tabs, modal, status bar |
| `tui_test` | synthetic events, golden surfaces, PTY smoke |
| `vtbuf` | ANSI oracle used by tests |

No package above owns argv parsing or CLI help; those stay in `roadmap-cli.md`.

## Runtime prerequisites

These enter the compiler or target ABI only if a consumer proves the need:

- `isatty(fd)` or an equivalent terminal check;
- termios snapshot/restore and raw mode;
- bounded readiness wait (`poll`/`select`) on stdin;
- window-size query and resize delivery (signal or bounded polling);
- nonblocking reads and buffered writes.

Until then, a package documents the missing primitive and refuses the target.
Raw `syscall()` remains inside `unsafe` and inside the library substrate.

## Gates

### TUI0 — Boundary and contract

- `prompt` remains linear questions; full-screen use is `tui_core`.
- `terminal` is the single color/width/TTY policy layer.
- Define the session contract: start, restore, idempotence, failure mid-setup,
  signal/abort restoration.
- Define the event contract and the surface coordinate model (cells, not
  bytes).
- Choose the first target: Linux x86-64.

**Exit:** docs state when to use prompt vs TUI; a non-TTY invocation produces a
typed error, not a broken screen.

### TUI1 — Safe session

- Snapshot termios; enter raw mode and alternate screen; hide cursor.
- Restore exactly once on normal exit, error, Ctrl+C and termination.
- A failed setup leaves no partial state that cannot be restored.
- The session owns stdin/stdout handles; no global mutation without cleanup.

**Exit:** PTY test covers start, quit, error and signal; before/after termios
bytes match.

### TUI2 — Input parser

- Incremental parser over byte chunks: keys, arrows, Home/End/Page, Enter,
  Esc, Tab, Backspace, Ctrl and Alt.
- Standalone Esc resolved by an explicit timeout, not a fixed read size.
- Mouse and bracketed paste as controlled extensions.
- Synthetic byte feeding for tests; malformed sequences are bounded.

**Exit:** unit tests cover partial sequences and every key; no blocking read in
the parser.

### TUI3 — Surface and diff

- `Cell` holds one decoded grapheme plus style where the target supports it;
  an ASCII/basic-UTF-8 contract is explicit.
- `surface_set/write/fill/clear`, clipping and style composition.
- Render a full frame and a dirty diff; identical frames emit nothing.
- Wide-cell replacement tracks both columns; control bytes are inert.

**Exit:** `vtbuf` consumes rendered ANSI and reconstructs the expected text;
dirty-frame tests pass.

### TUI4 — Event loop

- `tui_run` owns input, resize, timers, redraw, quit and tick.
- No busy loop when idle; a bounded wait is used.
- Commands are explicit: none, quit, redraw, timer.
- The model is user-owned; update returns the next state or a command.
- Because the language has no closures, the runner uses an explicit state
  machine or handler IDs, not a generic callback.

**Exit:** a demo runs through a scripted event sequence and a PTY smoke.

### TUI5 — Layout and widgets

- `Rect`, horizontal/vertical split, fixed/percent/fill, padding, scroll
  viewport.
- Focus chain with next/prev/id and event routing.
- Stateful list/table/text input/textarea/tabs/modal/status bar; widgets render
  into `Surface` and never read stdin.
- Widget text uses `text_buffer`/`text` semantics, not ad-hoc slicing.

**Exit:** demo uses header/body/status and two widgets; render/focus tests pass
without a terminal.

### TUI6 — Testability

- Synthetic key/resize/tick events, deterministic run report.
- Golden surfaces; golden ANSI only where necessary.
- `vtbuf` applies the diff and validates the final screen.
- PTY smoke covers start/restore, alt screen, resize, real input and quit.
- No test requires an interactive human terminal.

**Exit:** one example has both a unit test and a PTY test in CI.

### TUI7 — Reference app and hardening

- `seed-tui-demo` (or `seed-commander`) proves the stack: list, preview,
  filtering, help, resize, quit.
- Restore on SIGTERM/SIGINT; redraw on resize without input; cached preview.
- Bounded 10k-entry scale run with recorded wall/CPU/RSS.
- Document Unicode limits honestly (CJK/emoji/combining).

**Exit:** PTY and scale fixtures pass; the app restores the terminal after a
forced signal.

## Non-goals

- A full widget framework before session/input/surface are correct.
- Perfect Unicode width in the first cut.
- Duplicating CLI parsing/help/completion.
- Depending on a specific terminal emulator or shell.
- A Linux-only API that leaks FDs or errno into safe code.

## Risks

| Risk | Mitigation |
|---|---|
| Terminal left broken on error | Safe session gate and signal restoration tests |
| Busy loop or blocking Esc | Bounded wait and timeout flush |
| ANSI strings in widgets | Surface-only rendering; `vtbuf` oracle |
| Unicode claims exceed support | Explicit ASCII/basic-UTF-8 contract |
| PTY tests become flaky | Deterministic unit tests first; PTY only for integration |
