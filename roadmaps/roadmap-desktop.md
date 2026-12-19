# Desktop WebView roadmap

Status: conditional · Baseline: `0.1.8-alpha` · Consumer: none yet · Depends on a platform webview library.

## Boundary

This track is for HTML/CSS/JS productivity apps. Sprout deliberately uses the
native `gui_core` path in `roadmap-gui-native.md` instead; it is not a WebView
consumer. No WebView package exists in `seed-libs` today.

| Package | Responsibility |
|---|---|
| `webview` | native webview window behind one Seed API |
| `desktop` | app/window lifecycle |
| `desktop_ipc` | bounded Seed↔JS request/response and events |
| `desktop_assets` | local asset origin and manifest |
| `desktop_security` | navigation allowlist, exposed-method list, CSP defaults |
| `desktop_packager` | per-platform installable artifact |

## Gates

### D0 — Backend choice

- Linux first with WebKitGTK; macOS WKWebView and Windows WebView2 later.
- Document that native widgets are `roadmap-gui-native.md`, games are
  `roadmap-game.md`.

**Exit:** written backend and dependency contract; no window claim yet.

### D1 — Minimal window

- Open a window with inline/local HTML; close returns a clean exit code.

**Exit:** a demo opens and closes on the first named platform.

### D2 — Lifecycle

- App/window ready, close/quit requested, resize; headless state tests.

**Exit:** lifecycle transitions pass without a live webview where possible.

### D3 — IPC bridge

- Registered handlers, request IDs, bounded JSON payloads and structured errors.

**Exit:** a button calls a Seed handler and updates the UI from the response.

### D4 — Assets and security

- Local origin only, manifest, no arbitrary file reads; navigation allowlist and
  explicit exposed-method list; separate dev/release policy.

**Exit:** out-of-allowlist navigation and unregistered calls are refused.

### D5 — Packaging

- Linux AppDir/tarball first; `.app` and Windows directory/MSIX later.

**Exit:** a repeatable package with assets and icon launches.

### D6 — Cross-platform backends

- Same Seed source opens the demo on at least two platforms; limits documented.

**Exit:** two named platform gates pass.

### D7 — Hardening

- CI smoke, long-run stability, payload stress, documented fallback.

**Exit:** one real consumer uses the packaged app.

## Non-goals

- Native component semantics (that is `roadmap-gui-native.md`).
- Shipping before a consumer exists; this track stays conditional.

## Risks

| Risk | Mitigation |
|---|---|
| WebView API drifts per platform | Narrow IPC contract, integration tests per gate |
| Security surface grows | Allowlists and default denial in D4 |
| Overlaps native GUI | Sprout is explicitly the native consumer, not this one |
