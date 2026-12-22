# Game roadmap

Status: active (validation track; G0–G5 Linux x86-64 package slice delivered; other platform packaging open) · Baseline: `0.1.8-alpha` · Consumer: `../../seed-apps/seed-garden` · Depends on a window/input backend and SDL3 for real presentation.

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

Delivered (2026-12-19, `linux-x86_64` X11): `src/loop.sd` adds a bounded
fixed-step `GardenClock` (`garden_clock_advance`, at most `max_steps` per call,
invalid arguments fail closed, excess time dropped and counted) and
`tests/loop_test.sd` verifies `seed-garden-loop: ok steps=5 dropped=437 ...`
headless. `tests/desktop_demo.sd` opens one neutral `gui_platform` X11 window,
uses the same clock/session and closes cleanly via the window close event or
`q` (`seed-garden-desktop: ok mode=pointer frames=4 steps=8`, `mode=keyboard
frames=5 steps=7`). The headless backend stays green in CI.

### G2 — Input

- Pointer/keyboard events mapped to board cells; focus and event ordering.

**Exit:** a scripted swap produces the expected board in both headless and real
backends.

Delivered (2026-12-19, `linux-x86_64` X11): `src/loop.sd` maps board pixels
to cells (`garden_cell_at`, gaps/outside rejected), pointer down/up press
state and WASD focus/Space select/swap with clamps. `tests/loop_test.sd` proves
a rejected non-adjacent drag leaves the game untouched and both pointer and
keyboard scripted swaps (`1→2`, seed 42) match `garden_replay` deterministically
(`checksum=377731886`), including same-cell/gap cases. The real X11 demo under
Xvfb + `xdotool` received actual pointer drag and key events and printed
`PASS: desktop pointer swap matches headless replay first=1 second=2
checksum=377731886` and `PASS: desktop keyboard swap matches headless replay
first=1 second=2 checksum=377731886`, then exited cleanly on `q`
(`seed-garden-desktop: ok`). Native coordinate mapping for non-X11 window
scales/backends remains open with G3–G5.

### G3 — 2D presentation

- Software reference surface first; SDL3 texture path second; same frame commands.

**Exit:** golden frames match between the software surface and SDL3.

Delivered (2026-12-19, `linux-x86_64`): `src/frame.sd` defines a deterministic
`GardenFrame` command stream (`CLEAR`, `RECT`, `TEXT`; bounded to 512
commands, validated before rendering) and a bounded `GardenSurface` software
raster with clipped rects, embedded 8x9 text, deterministic checksum and PPM
output. Initial and post-swap frames render 71 commands with golden checksums
`397303309` and `400872832`; invalid dimensions/commands fail closed without
mutating pixels (`tests/frame_test.sd`: `seed-garden-frame: ok
initial=397303309 swapped=400872832 commands=71`). `src/sdl3_backend.sd`
drives the installed SDL3 runtime (`libSDL3.so.0`, 3.4.22) through FFI: dummy
video driver if unset, hidden window, `software` renderer, RGBA32 texture
created from the command-rendered surface, render, `SDL_RenderReadPixels`,
`SDL_SaveBMP`, and a 24-bit bottom-up BMP pixel comparator.
`tests/sdl3_golden_test.sd` verifies initial and swapped frames pixel-for-pixel
against SDL3 readback (`seed-garden-sdl3-golden: ok pixel_equal=1
initial=397303309 swapped=400872832`) plus blank/missing/malformed/invalid
frame negatives. The SDL3 path currently uploads the reference software
surface as its texture (same commands); GPU-native rect batching and other
targets remain open with G4/G5.

### G4 — Assets and audio

- Bounded asset manifest, small atlas and two sounds with explicit provenance.

**Exit:** a packaged demo loads assets relative to the executable and releases
them on shutdown.

Delivered (2026-12-19, `linux-x86_64`): `assets/manifest.txt` (775 bytes,
max 4096) is a strict `seed-garden-assets-v1` manifest with required
provenance for one 48x8 P3 tile atlas (`atlas.ppm`, 4148 bytes, CRC
`3039157150`, 384 RGB pixels) and two original 8-bit mono 8000 Hz PCM WAVs
(`select.wav` 124 bytes/80 samples CRC `907289535`; `match.wav` 164
bytes/120 samples CRC `2285389419`). `src/assets.sd` resolves the asset
root via `/proc/self/exe` (`garden_exe_dir`), loads beneath the root with
`try_read_file_beneath`, validates header/keys/duplicates/bounds/path
safety/provenance/CRC/size, parses strict P3 PPM and RIFF/WAVE chunks, and
exposes bounded atlas/sound accessors plus deterministic
`garden_assets_release`. `tests/assets_test.sd` verifies the positive load,
atlas pixels, sound metadata/samples, double-load refusal, release/reload
(`released=586`) and negative cases (missing/bad header, unknown/duplicate
key, placeholder/empty provenance, path traversal/separator, CRC mismatch,
oversized manifest, malformed PPM/WAV with matching CRC, missing sound file)
while preserving destination state on failure:
`seed-garden-assets: ok atlas=48x8/384 sounds=2 samples=200 released=586`.
`tests/assets_demo.sd` compiled as a packaged executable with `assets/`
beside it and run from `/tmp` (proving executable-relative resolution)
prints `seed-garden-assets-demo exe_dir=/tmp/opencode/garden_pkg
root=/tmp/opencode/garden_pkg/assets atlas=48x8/384 sounds=2
select=80@8000B8 match=120@8000B8 samples=200 crc=3039157150` and
`seed-garden-assets-demo: ok released=586 loaded=0 pixels=0 samples=0`.
Audio-device playback remains outside this loader slice; G5 packaging/
promotion remains open.

### G5 — Packaging and promotion

- Repeatable Linux x86-64 package first; Windows and macOS after their GUI
  backends exist; Android/iOS via `roadmap-mobile.md`.

**Exit:** an installed artifact launches, plays one level and cleans up.

Delivered Linux x86-64 package slice (2026-12-19): `tests/packaged_game.sd`
loads assets relative to `/proc/self/exe` (atlas 48x8/384, two sounds/200
samples), plays level 1 seed 42 through the shared pointer session
(`outcome=1 moves_played=17 moves_left=7 score=5100 checksum=382344191`),
renders the final 71-command software frame (`frame=529786124`) and releases
all assets on shutdown (`released=586 loaded=0 assets=0`, exit 0).
`tools/package_linux.sd` produces a deterministic GNU ustar artifact root
`seed-garden-linux-x86_64/` with binary `seed-garden` (0755), `package.txt`
and `assets/` sibling files (0644), uid/gid 0, mtime `@0`, sorted names, plus
`<artifact>.sha256`. Two independent compilations of the packaged game had
identical binary SHA-256
`5d4a2642df6e4c1c2c7d2a612319faeb9c17139de7fd89c2654568e1182c4b3e`; two
package runs produced identical tar SHA-256
`8d079658c6004e1b2585ffa96c5637da2406d61763e3cb126ca03e60f83ad72e` and
`cmp` reported identical bytes. `tools/install_linux.sd install <tar>
<prefix>` verifies the sidecar SHA-256 before extracting, checks the
installed layout and writes `seed-garden-install.txt`; `uninstall <prefix>`
removes both package and receipt. Running the installed binary from `/tmp`
printed `seed-garden-packaged launch exe_dir=
/tmp/opencode/g5install/seed-garden-linux-x86_64 root=.../assets ...`,
`seed-garden-packaged level=1 seed=42 outcome=1 moves_played=17
moves_left=7 score=5100 checksum=382344191 frame=529786124 commands=71` and
`seed-garden-packaged: ok released=586 loaded=0 assets=0` with exit 0;
tampering one byte made install fail closed on SHA-256 mismatch. The packaged
game binary is the headless/software-frame playthrough; Windows/macOS/Android/
iOS artifacts, GUI-shim bundling, signing and store packaging remain open.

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
