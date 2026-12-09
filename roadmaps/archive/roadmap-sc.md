# seed-commander roadmap

Status: conditional application · Baseline: `0.1.5-alpha` · Depends on
`roadmap-tui.md`, `seed-libs/fs`, `text`, `path` and the CLI conventions.

`seed-commander` is a keyboard-first full-screen file manager: explorer and
content panes, metadata, an internal viewer/editor, safe file operations and a
deterministic snapshot mode. The old roadmap was a mature Grove app; this is a
from-scratch application plan on the current TUI stack.

## Product boundary

- The application owns navigation, selection, dialogs, viewer/editor state and
  file-operation policy.
- Shared terminal, layout, surface, input and widget behavior stays in the TUI
  packages.
- No shell string is used for copy, move, delete or rename; operations use
  typed filesystem APIs.
- A non-interactive `--snapshot` mode renders one deterministic frame for
  tests; a non-TTY run without `--snapshot` fails with a typed error.

## Current baseline

- `seed-libs/fs` and `path` cover file open/read/write, directory listing and
  error values.
- The TUI stack is planned, not present; SC0 cannot start until TUI1–TUI5 have
  their first slice.
- The language has no closures, so the app uses explicit state structs and a
  command enum.

## Gates

### SC0 — Contract and scaffold

- Define the minimum terminal size, key map, startup path argument,
  `--hidden`, `--readonly`, `--no-color` and `--snapshot`.
- Define exit codes: `0` normal quit, `1` startup/runtime failure, `2` invalid
  usage.
- Establish the app package under `examples/` or a sibling `seed-apps/` (not
  the compiler tree) and a deterministic snapshot test.
- Document that a directory argument is optional and defaults to cwd.

**Exit:** `seed build` produces the app; `--snapshot` prints one escape-free
frame; help/version work.

### SC1 — Read-only navigator

- One explorer pane with sorted entries, `..` pinned first, hidden-file policy.
- Selection, scroll, parent navigation with previous-child memory.
- Enter opens a directory; focus marker and status line.
- No mutation yet.

**Exit:** PTY test navigates a fixture tree and quits with the terminal
restored.

### SC2 — Metadata, sorting and filtering

- Name, size and modification time for a selected regular file.
- Sort by name/extension/size/mtime, ascending/descending, deterministic
  tie-break.
- Incremental name filter; stable selection across refresh.
- Bounded symlink target inspection (no follow for operations).

**Exit:** unit tests cover sort/filter/selection; snapshot is stable across
runs.

### SC3 — Safe filesystem operations

- Create file/directory, rename, copy one file, copy tree, delete and move.
- Reject collisions by default; optional skip, `.copy-N` or explicit overwrite
  with confirmation.
- Revalidate source identity (device/inode/mount) before mutation; refuse
  symlink copy; delete symlinks as leaves.
- Cross-filesystem move reports the partial state (copied destination, source
  remains).
- Cancellation between entries/chunks; rollback partial tree copy.
- Use relative operations under opened parent descriptors where the platform
  allows it.

**Exit:** destructive tests run on fixtures; failure paths leave no silent
data loss and report state.

### SC4 — Internal viewer

- F3-style viewer with a bounded window (64 KiB first cut), page/start/end and
  whole-file forward/backward search.
- Text and hex modes; stable identity and modification-version notice.
- No shell pager for the built-in path.

**Exit:** viewer tests cover movement/search/truncation; a changed file is
detected.

### SC5 — Internal editor

- F4-style UTF-8 editor: scalar-safe cursor/viewport, insert/delete, selection,
  clipboard, search/replace, bounded undo/redo.
- LF/CRLF detection and preservation; atomic save/save-as; dirty guard.
- Enforce a documented size limit (1 MiB first cut) and refuse invalid UTF-8
  before entering the editor.

**Exit:** byte-exact save tests for LF and CRLF; undo bound and atomic save
covered.

### SC6 — Discoverability and configuration

- Help overlay, command palette or key hints; per-panel back/forward history.
- Bounded recursive name search without following symlinks.
- Config file for colors/key policy if a real need appears; otherwise document
  defaults.

**Exit:** every key is discoverable in-app; config errors are typed.

### SC7 — Hardening and preview release

- PTY suite: navigation, viewer, editor, search, collision policies,
  cancellation, overwrite rollback, ancestor replacement, signal restore.
- 10k-entry scale budget (wall/CPU/RSS).
- Install/uninstall fixture and a readonly corpus.
- Snapshot and interactive color contracts separate; `--no-color` keeps the
  TUI and disables only styling.
- Release note lists supported targets and limits.

**Exit:** the PTY and scale suites pass on Linux x86-64; the app is usable for
daily file management and no P0 data-loss path is open.

## Non-goals

- A general plugin system.
- Remote file systems (SSH/SFTP) in the first release.
- Full Midnight Commander feature parity.
- A graphical file manager.
- Operations that hide partial failure or use shell interpolation.

## Risks

| Risk | Mitigation |
|---|---|
| Data loss on copy/move/delete | Identity revalidation, atomic temp+rename, confirmation, rollback tests |
| Editor corrupts encodings | Detect LF/CRLF, refuse invalid UTF-8, byte-exact tests |
| TUI dependency slips | SC0 waits for the TUI session/input/surface slice |
| Terminal not restored | Signal/PTY tests and idempotent restore |
| Scope grows into a plugin platform | One consumer, one app, explicit non-goals |
