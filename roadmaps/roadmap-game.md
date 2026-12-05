# Game roadmap — small native games

Status: conditional · Baseline: `0.1.5-alpha` · Depends on FFI to SDL3,
`seed-libs/fs`/`text`/`http`, and structured `spawn`.

The old game roadmap shipped an extensive Grove stack (`gfx2d`, `gfx3d`,
codecs, HLS, asset pipeline, Seed Garden/Seed MMO). This version reimplements
the smallest useful path: SDL3 window/input/audio, a 2D renderer, assets, a
fixed-step loop and headless-testable game logic. It is not a game engine and
not a native UI toolkit.

## Objective

Build small 2D desktop games and interactive media apps with:

- one window and a game loop;
- keyboard/mouse/gamepad input;
- 2D sprites, shapes and text;
- audio playback and a simple mixer;
- asset loading with bounded caches;
- deterministic logic independent of the window;
- packaging for at least one desktop target.

## Backend choice

1. **SDL3** — selected first: window, input, audio, timers and GPU/2D paths;
   available on Linux, Windows and macOS.
2. **raylib** — optional simpler backend for demos.
3. **Custom GPU stack** — only after a measured need; not part of this plan.

Native UI widgets are for tools, not gameplay. Games use a media runtime.

## Packages

| Package | Responsibility |
|---|---|
| `game` | app lifecycle, init/update/render/shutdown |
| `game_window` | window, fullscreen, display, resize, close |
| `game_input` | keyboard, mouse, text, controller state |
| `gfx2d` | clear, shapes, textures, sprites, text, camera |
| `game_audio` | mixer, channels, looping, volume, low-latency helpers |
| `audio` | shared device/playback foundation |
| `game_assets` | images, sounds, fonts, manifest, bounded cache |
| `game_time` | delta, fixed step, frame cap, timers |
| `game_math` | vectors, rectangles, transforms, collision |
| `game_test` | fake input, fixed-step scripts, golden state |
| `game_save` | versioned checksummed state, atomic replace, corrupt quarantine |
| `game_platform` | backend ABI selected at build time |

Packages may live in a separate repository if they are not general-purpose
libraries; the compiler does not grow a game runtime.

## Gates

### G0 — Boundary and backend

- Declare SDL3 first; document the system dependency and version.
- Define the game loop contract: fixed step, variable delta, frame cap, VSync.
- Define ownership: window, renderer, textures, audio streams and assets have
  explicit lifetimes.
- Define what is logic (headless) vs. platform (window/input/audio).

**Exit:** a design note and a build of the SDL3 FFI binding on Linux; no game
claim yet.

### G1 — Window and loop

- Create a window, run init/update/render, close on quit/Esc.
- `game_time` provides monotonic delta, fixed-step accumulator and frame cap.
- A headless runner executes the same update function with scripted frames.

**Exit:** a window opens, draws a moving rectangle and exits cleanly; the
headless runner matches the logic.

### G2 — Input

- Keyboard, mouse position/buttons/wheel, text input and controller state.
- Copy-only snapshots; no global mutable input hidden in a library.
- Fake input constructors for tests.
- Hot-plug behavior documented.

**Exit:** a demo moves/shoots with keyboard/mouse and replays a scripted input
sequence headlessly.

### G3 — 2D graphics

- Clear, rectangles, lines, circles, textures, sprite rotation/flip, text.
- Camera/viewport and basic batching; bounded draw calls.
- Texture lifetime tied to the renderer; lost-device handling documented.
- Software/headless renderer for golden frames if practical.

**Exit:** a sprite demo renders consistently; a golden frame test exists.

### G4 — Assets

- Manifest and bounded caches for images, fonts and sounds.
- PNG decode (or a documented image format), WAV decode first; compressed audio
  later.
- Dev reload and release embedding.
- No unbounded memory growth from repeated loads.

**Exit:** the demo loads a sprite sheet, font and sound; cache eviction is
tested.

### G5 — Audio and mixer

- Default device, play file/bytes, volume/mute, pause/resume/stop.
- Channels, looping and a simple game mixer.
- Clean shutdown; no click/pop or leaked device on exit.
- Shared foundation with desktop apps where possible.

**Exit:** a notification/effect/music demo plays and releases the device.

### G6 — Math, collision and testable logic

- Vectors, rectangles, transforms, AABB/circle collision, simple spatial
  queries.
- Game state is a value; update(dt, input) returns the next state.
- Deterministic RNG for tests; property tests for collision invariants.
- No hidden allocation in the fixed-step path unless measured.

**Exit:** a small game (pong/breakout) shares one logic model between windowed
and headless runs.

### G7 — Packaging and distribution

- Linux tarball/AppImage first; then Windows portable/installer and macOS
  `.app`/DMG.
- Bundle assets, icon, metadata and license.
- Signing is a platform release gate, not a compiler gate.
- Document runtime dependencies (SDL3, GPU driver).

**Exit:** a packaged demo runs from an arbitrary directory on the named
target.

### G8 — Hardening and promotion

- Frame-time and memory budgets recorded on the reference host.
- Resize, focus loss, device reset, audio device change and controller
  disconnect tests.
- No unbounded asset/texture growth; save corruption is detected.
- One real small game ships with source and a reproducible build.

**Exit:** the game builds/tests through the installed workflow; the release note
lists the target and limits.

## Non-goals

- A general game engine, editor or 3D engine.
- Console/mobile stores in the first cut.
- A custom GPU stack before SDL3 proves insufficient.
- A general UI toolkit.
- Streaming video, HLS or a codec zoo in the first release.
- Treating a windowed demo as proof of gameplay correctness.

## Risks

| Risk | Mitigation |
|---|---|
| SDL3 FFI and ABI churn | Pin the version, isolate the binding, smoke-test the target |
| Audio device complexity | Start with file/bytes playback; add mixer after |
| Renderer scope explodes | 2D only; measure before 3D |
| Logic coupled to the window | Headless update contract from G1 |
| Asset memory growth | Bounded caches and eviction tests |
| Platform packaging late | G7 required before promotion |
