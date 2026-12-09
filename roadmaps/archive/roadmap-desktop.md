# Desktop roadmap — WebView-first applications

Status: conditional · Baseline: `0.1.5-alpha` · Depends on `seed-libs/http`,
`web`, `json`, `fs`, `text` and FFI to the platform WebView.

The old desktop roadmap was a Grove plan with a full package set. This version
reimplements the same product idea with the current tools: Seed owns state,
files, processes and backend logic; a platform WebView renders local
HTML/CSS/JS; a typed IPC bridge connects them. It is not a native widget
toolkit and not a game runtime.

## Objective

Let a small Seed program open a native window with local UI assets, expose
named backend methods to JavaScript, emit events back to the UI, package the
app, and shut down cleanly. Linux x86-64 is first; macOS and Windows follow
as tested slices.

## Boundary

| Package | Responsibility |
|---|---|
| `webview` | Platform WebView bindings and host window integration |
| `desktop` | App/window lifecycle, run loop, metadata |
| `desktop_ipc` | Named invoke/response, event emission, request IDs, payload limits |
| `desktop_assets` | Local asset resolution, embedded manifest, MIME, dev reload |
| `desktop_security` | Navigation allowlist, local-origin policy, CSP defaults, exposed-method allowlist |
| `desktop_packager` | Icons, resources, portable bundle and platform packaging |
| `audio` | Shared notification/playback API (optional first cut) |
| `desktop_test` | IPC/asset tests, headless lifecycle, optional WebView smoke |

No closures are available; IPC handlers use name → handler-ID dispatch with a
user-owned switch/table.

## Gates

### D0 — Product and backend choice

- Declare WebView-first; native widgets remain `roadmap-gui-native.md`; games
  remain `roadmap-game.md`.
- Choose the first backend: WebKitGTK on Linux.
- Document install dependencies and the fact that the app still needs the
  platform WebView runtime.
- Define the asset and IPC security model before code.

**Exit:** the boundary and first backend are documented and reviewed.

### D1 — Minimal window

- `desktop_app`, `desktop_window`, title/size, close, run loop.
- Load inline HTML and a local file.
- Return a clean exit code on close.
- A non-TTY/headless mode can run lifecycle tests without a window.

**Exit:** a demo opens a WebView window and exits cleanly; a headless test
covers the lifecycle state machine.

### D2 — Lifecycle

- App ready, window ready, close requested, quit requested.
- One window in the first cut; the model allows more later without promising
  it.
- Resize/move/fullscreen APIs where the backend supports them.
- Background tasks cannot block the UI; results return through the loop.

**Exit:** state transitions are tested; a background task updates the UI after
completion.

### D3 — IPC bridge

- `desktop_handle(app, name, handler_id)` and a typed request/response payload.
- JSON payloads with bounded size; structured errors; request IDs for async.
- Seed-to-UI events.
- Only registered names are callable; unknown names are refused.

**Exit:** a UI button calls a Seed handler and updates the page; an unknown
method and an oversized payload are refused and logged.

### D4 — Assets and development mode

- Resolve `resources/` assets; embedded manifest for release.
- A local-origin scheme or controlled static server; MIME handling.
- Dev cache-busting/reload; no arbitrary `file://` read from the page.
- Release mode works without a development server.

**Exit:** the demo uses local HTML/CSS/JS; release and dev asset paths are
tested.

### D5 — Security policy

- Navigation allowlist; block remote navigation by default.
- Block uncontrolled `file://`.
- CSP defaults and a separate dev/release policy.
- Exposed native methods are explicit; no unrestricted bridge.
- Document that the WebView is not a trusted browser sandbox.

**Exit:** attempted out-of-policy navigation and unregistered IPC are blocked
with a test.

### D6 — Packaging

- Linux portable tarball/AppDir first; icon, metadata, resources, launcher.
- Later: AppImage, macOS `.app`, Windows portable/MSIX.
- Package without a development toolchain (the app still needs the system
  WebView runtime).

**Exit:** a packaged demo runs from an arbitrary directory and finds its
resources.

### D7 — Cross-platform backends

- macOS WKWebView; Windows WebView2.
- Same Seed API, documented platform limitations.
- Each backend has a real smoke test; no backend is claimed from a build only.

**Exit:** the demo opens on at least two platforms with the same source and
documented differences.

### D8 — Testing and hardening

- IPC and asset tests without a real WebView.
- Fake-backend lifecycle tests.
- Optional headless/real WebView smoke in CI.
- Packaging verification and `--verbose` diagnostics.
- Crash/exit cleanup: close windows, stop tasks, release resources.

**Exit:** the demo has deterministic tests plus one real backend smoke; no
orphan process or missing asset on exit.

## Non-goals

- A native widget toolkit (see `roadmap-gui-native.md`).
- Bundling Chromium or a browser engine.
- Treating the WebView as an unrestricted browser.
- Coupling apps to one JavaScript framework.
- A desktop-only audio API; share the audio foundation.

## Risks

| Risk | Mitigation |
|---|---|
| WebView FFI and run-loop complexity | One backend, minimal window, headless tests |
| IPC becomes an RCE surface | Allowlist, typed payloads, local origin, CSP |
| Main thread blocking | Tasks return through the event loop; UI work stays on the UI thread |
| Packaging is an afterthought | D6 required before promotion |
| Platform APIs diverge | Same API, per-backend limits documented |
