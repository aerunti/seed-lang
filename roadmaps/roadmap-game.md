# Game roadmap

Status: active (validation track) · Baseline: `0.1.8-alpha` · Consumer: `../../seed-apps/seed-garden` · Depends on a window/input backend and SDL3 for real presentation.

## Decision

`seed-a` validated games with Seed Garden, an 8×8 match-3 with a deterministic
pure core, an SDL3/GFX2D desktop adapter and a shared mobile adapter. This track
does not port those packages. It rebuilds the smallest honest slice in the
current subset: the rules core first, then one window/input backend, then
presentation and packaging.

Desktop games use SDL3 + SDL3_GPU. A game is not a desktop app: do not force
SDL3 to provide menus, widgets, accessibility or dialogs — those belong to
`roadmap-gui-native.md`. Mobile game work follows `roadmap-mobile.md`.

## Boundary

| Layer | Responsibility |
|---|---|
| `seed-apps/seed-garden/src/garden.sd` | deterministic rules, board, scoring, replay, no FFI |
| `tests/garden_test.sd` | rule fixtures, determinism, failure paths |
| window/input | SDL3 event pump or the headless test backend |
| presentation | SDL3 textures / a bounded software surface |
| audio/assets | deferred until the core and input are stable |

## Gates

### G0 — Deterministic rules core (done for Seed Garden)

- 8×8 board, six tiles, swap adjacency, match detection, collapse/refill with a
  seeded PRNG, cascades, level/scoring tables and a replay checksum.
- Pure Seed, no FFI, no window; failure is explicit, never a panic.

**Exit:** `garden_test.sd` passes and prints `ok`; a replay yields the same
checksum on repeated runs.

### G1 — Window and fixed-step loop

- Register the window target and a fixed-step loop with a bounded frame budget.
- Headless backend stays green for CI.

**Exit:** a demo opens and closes a window through one backend, with a clean exit.

### G2 — Input

- Pointer/keyboard events mapped to board cells; focus and event ordering.

**Exit:** a scripted swap produces the expected board in both headless and real
backends.

### G3 — 2D presentation

- Software reference surface first; SDL3 texture path second; same frame commands.

**Exit:** golden frames match between the software surface and SDL3.

### G4 — Assets and audio

- Bounded asset manifest, small atlas and two sounds with explicit provenance.

**Exit:** a packaged demo loads assets relative to the executable and releases
them on shutdown.

### G5 — Packaging and promotion

- Repeatable Linux x86-64 package first; Windows and macOS after their GUI
  backends exist; Android/iOS via `roadmap-mobile.md`.

**Exit:** an installed artifact launches, plays one level and cleans up.

## Non-goals

- Porting `gfx2d`, `game_audio`, `audio_opus` or `audio_flac` before G3.
- AppImage/Flatpak/MSIX/DMG variants before G5.
- Reusing the game core as a widget toolkit.

## Risks

| Risk | Mitigation |
|---|---|
| Rules depend on a renderer API | G0 core has no FFI and is tested headlessly |
| Random refill breaks determinism | Seeded PRNG and replay checksum in G0 |
| SDL3 port expands scope | Software reference first; one backend per gate |
