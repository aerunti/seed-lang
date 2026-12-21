# Changelog

All notable changes to Seed are recorded here. The project is alpha; the
`0.x` line makes no compatibility promise beyond what a release documents.

## [Unreleased]

### Fixed

- 2026-12-21: task arenas reclaim fully dead older segments before a grow would
  exceed the 8 MiB budget, so the cap measures the live working set instead of a
  task's lifetime churn. Task segments carry a 32-byte header with the saved
  cursor. Gates: `gates-fast` 372/372, task-arena, task-allocator,
  arena-reclaim, tasks-threads, parallel-for, runtime-limits, limits and the
  `seed-libs/mem` test.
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

- 2026-12-19: Android arm64 JNI validated on the arm64 `macmini` emulator:
  the AArch64 shared writer emits `.dynstr/.dynsym/.hash/.dynamic` section
  headers, page-congruent 16 KiB segments and aligned dynamic tables; JNI
  exports preserve x19-x29, seed the x86-model stack from SP, point MA_GS at
  zeroed data and shuffle AAPCS64 arguments into the x86 register map. The
  Seed Garden activity logs lifecycle/surface/insets/touch (`adb input` tap
  and swipe) and shows `nativeAdd=42`, on both the 4 KiB and the
  `google_apis_ps16k` 16 KiB-page emulators; EditText keyboard/IME input,
  system clipboard and a real Android `Bitmap` view filled pixel-by-pixel
  from the Seed JNI raster (screenshot-verified, tap toggles green-to-red).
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
