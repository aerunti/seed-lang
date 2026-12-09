# Adaptive UI framework roadmap

Status: experimental · Baseline: `0.1.5-alpha` · Depends on the core language,
`seed-libs/text`, and a platform window/input backend.

The old roadmap replaced a GTK4-first plan with a Seed-owned, renderer-neutral
UI framework. That direction still makes sense, but none of the Grove packages
exist and the current core has no generics, traits, closures or async. This
version reimplements the smallest honest path: a headless component model, a
display list, text/layout/accessibility contracts, then one real backend.

It is deliberately behind desktop WebView (`roadmap-desktop.md`) in product
priority. WebView proves app demand earlier; this framework exists only when a
consumer needs native, non-WebView UI.

## Objective

One Seed codebase should express components, state, layout, text and
accessibility once, while backends provide windowing, presentation, input and
system integration. Visual style adapts per platform; application logic does
not fork.

## Architecture

```text
application model/state
  -> components + messages
  -> layout + style + text + semantics
  -> platform-independent display list
  -> renderer + backend (headless, Linux, Windows, macOS, mobile, bare)
```

| Layer | Responsibility |
|---|---|
| `ui_core` | component identity, messages, state updates, lifecycle, effects |
| `ui_layout` | stack/grid/flex constraints, scroll, viewport, safe area |
| `ui_style` | tokens, themes, density, dark mode, contrast |
| `ui_text` | font discovery, shaping, fallback, bidi, measurement, IME |
| `ui_render` | display list, clipping, transforms, images, opacity |
| `ui_input` | mouse/touch/stylus/keyboard, focus, gestures, hit testing |
| `ui_semantics` | accessibility tree, roles, labels, actions, live regions |
| `ui_animation` | clock, interpolation, transitions, reduced motion |
| `ui_platform` | window/surface, lifecycle, clipboard, drag-and-drop |
| `ui_backends` | headless, Linux, Windows, macOS, Android, iOS, bare |
| `ui_test` | synthetic events, golden frames, headless backend |

No callbacks are assumed: component messages are values and handlers are
explicit IDs or a user-owned dispatch function.

## Gates

### UI0 — Contract and prototypes

- Freeze component identity, message/update model, ownership of state and
  resources, and the display-list command set.
- Prototype two renderer strategies (software and GPU) and measure frame and
  memory cost before choosing.
- Decide text strategy: own shaping vs. an FFI bridge (HarfBuzz/FreeType or
  platform text), with a portable fallback.
- Define accessibility as part of the component contract, not an add-on.
- Explicitly defer theming breadth and animation polish.

**Exit:** reviewed architecture and measured prototypes; no backend claims.

### UI1 — Headless core

- Component tree, stable IDs, message dispatch, retained state and update.
- Layout tree and a deterministic frame description.
- `ui_test` can build a tree, send events and snapshot the display list without
  a window.
- Ownership: no tracing GC; resources drop deterministically.

**Exit:** a counter/list demo renders and updates headlessly with golden
frames.

### UI2 — Layout, input and software renderer

- Flex/stack/grid constraints, padding, scroll, viewport and safe area.
- Mouse/touch/keyboard events, hit testing and focus.
- Software renderer to a byte buffer; clipping and transforms.
- Unicode text can be measured and drawn at a basic level.

**Exit:** a small gallery renders consistently on the headless backend.

### UI3 — Text, IME and accessibility

- UTF-8 decoding, grapheme clusters, bidi, fallback and font metrics.
- IME pre-edit/candidates where the backend supports it.
- Accessibility tree, roles, names, actions and focus order.
- Honest limits for CJK/emoji/combining text.

**Exit:** text measurement and semantics tests pass; one screen reader action
is demonstrated on a real backend.

### UI4 — First real backend (Linux)

- Window/surface, lifecycle, input, clipboard and DPI.
- Software renderer first; GPU later.
- One gallery application runs on Linux x86-64.
- Packaging and dependency documentation.

**Exit:** the gallery runs natively, resizes, handles input and exposes
accessibility; a headless run stays green.

### UI5 — Windows and macOS

- Same component and display-list contract; platform-specific window/input.
- macOS arm64 first for Apple; Windows x86-64 for the beta target.
- No fork of application source; platform differences are documented.

**Exit:** the gallery runs on both with the same source; limitations are
listed.

### UI6 — Accelerated renderer

- GPU path chosen in UI0; shader/resource lifetime tied to the surface.
- Fallback to software on unsupported devices.
- Measure startup, frame time and memory against the software baseline.

**Exit:** a recorded comparison; no correctness regression.

### UI7 — Mobile and other backends

- Android/iOS only after `roadmap-mobile.md` has a target slice.
- Bare/Savana only if a real compositor consumer exists.
- Each backend is a vertical slice with tests.

**Exit:** the gallery runs on the named platform; unsupported services are
refused.

### UI8 — Native bridge and platform services

- Embed a platform view; native dialogs; sharing, camera and file pickers.
- Typed plugin boundary; no raw handles in safe public APIs.
- Permission prompts and failure paths.

**Exit:** one native service works from the gallery on a real platform.

### UI9 — Tooling and hardening

- Headless CI, golden frames, event scripts, accessibility checks.
- Inspector/profiler only if a consumer demands it.
- Reduced motion, high contrast, keyboard-only navigation.
- Long-run memory and input stress.

**Exit:** the framework is usable by one non-demo app; no P0 rendering or
accessibility defect remains.

## Non-goals

- A Flutter/Qt-class framework in the first release.
- A GTK/AppKit/WinUI wrapper as the component model.
- WebView parity (that is `roadmap-desktop.md`).
- Game rendering (that is `roadmap-game.md`).
- Hot reload before correctness.
- A full widget catalogue before text/accessibility/input work.

## Risks

| Risk | Mitigation |
|---|---|
| Framework exceeds the team and language | Headless core first; one real backend; WebView covers earlier demand |
| Text shaping is underestimated | Decide own vs FFI in UI0; measure |
| Accessibility is retrofitted | Semantics in the component contract from UI1 |
| Renderer churn | Display list is the contract; backends are replaceable |
| No closures makes event dispatch awkward | Messages + IDs + explicit dispatch; prove it in UI1 |
| Mobile scope expands too early | UI7 requires the mobile target slice first |
