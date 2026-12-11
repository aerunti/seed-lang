# Development guide

## Compiler layout

The stage-0 compiler is C11 in `bootstrap/`. It compiles
`compiler/seedc.sd`, a Seed compiler that emits static x86-64 Linux ELF
executables by default. `extern fn` imports opt into dynamically linked ELF.
Compiler modules are imported by `seedc.sd`; imports flatten in
order, and the bootstrap parser pre-scans the import tree so functions can
reference later declarations.

| Path | Purpose |
|---|---|
| `compiler/seedc.sd` | Compiler state, target setup and driver |
| `compiler/parser.sd`, `ck_*.sd` | Front end; semantic checks split by job (moves, parallel, builtins, calls, expr, stmts, program) |
| `compiler/rt_*.sd`, `compile_driver.sd`, `ffi_image.sd`, `emit_boot_image.sd` | Runtime stubs by area (file, process, fs, containers, alloc, image, net), the compile driver and image writers |
| `compiler/lower.sd`, `encode.sd`, `types.sd` | Lowering, encoding and layouts |
| `compiler/codegen.sd` | Emitter facade; imports its parts in source order |
| `compiler/cg_helpers.sd` | Slots, literals and compiler analyses |
| `compiler/cg_expr.sd` | Expression lowering and calls |
| `compiler/cg_memory.sd` | Ownership and scope cleanup |
| `compiler/cg_aggregates.sd` | Structs, lists, maps and copies |
| `compiler/cg_io_tasks.sd` | Printing, I/O and task setup |
| `compiler/cg_control.sd` | Branches, loops and statements |
| `compiler/cg_function.sd` | Function setup and emission |
| `compiler/target_macos_arm64.sd` | M1/M2 dynamic Mach-O arm64 writer (ints, control, calls, recursion, structs, arrays, string locals, print) |
| `compiler/target_macos_x86_64.sd` | M5 dynamic Mach-O x86-64 container/writer (core subset + pthread tasks, files/directories/sockets, args(), libSystem FFI bind table, non-PIE low image, self-contained 4 KiB ad-hoc signature); `make macos-x86-64-gates` runs the smoke, the 370-case corpus and the self-host fixed point |
| `bootstrap/` | C stage-0 compiler and its fixtures |
| `tests/` | Native, safety, bootstrap and optimization gates |

The codegen parts follow their original declaration order. Keep that order:
function identifiers and generated LIR depend on it. Cross-part helpers are
exported only where the Seed module checker requires it. Add or reorder a part
only with the bootstrap and LIR gates green.

The backend is currently x86-64 with an ELF writer and a PE/COFF writer, plus
the M2 `macos-arm64` sibling writer for ints, control flow, calls, recursion,
structs, fixed arrays, string locals and print. A new target is a sibling
descriptor plus backend and image writer, not a branch in the front end. The accepted target order, CI gates and the split between
compiler runtime primitives and `seed-libs` packages are in
[PLATFORMS.md](PLATFORMS.md).

## Build and checks

```sh
make -C bootstrap seed0       # build the C stage-0 compiler
make gates-smoke              # docs/spec/budget/surface audit
make gates-fast               # core compiler corpus + surface, shared toolchain
make gates-broad              # complete behavior matrix, no compiler/self-host
make gates                    # gates-full: broad + cold chain + compiler + self-host + seedbuild
make cold-chain               # explicit cc -> seed0 -> S1 rebuild and self-check
make docs                     # language/spec/corpus consistency
make budget                   # language surface + target ABI budget
make surface-audit            # who consumes each target ABI name
make install-check            # install in a temporary prefix and run a program
make libs                     # optional sibling library tests and CLI consumer
```

`gates-fast` and `gates-broad` build `seed0`/`seedc` once through the
`toolchain` target and export `SEED0`, `SEEDC`, `SEEDC_SELF` and
`SEEDC_NATIVE`. The behavior tests reuse those binaries. The `cold-chain` target
is the only one that rebuilds from `cc -> seed0 -> S1`; `gates-full` runs it, so
the bootstrap validation is not lost. `JOBS=N` can run independent broad gates in
parallel; the default is 1 for deterministic logs.

The primary gate groups are:

- `test-native`, `control-native`, `fuzz-native`: accepted/rejected programs,
  mutation controls and parser robustness.
- `intersections`, `limits`, `runtime-limits`, `arena-reclaim`,
  `task-allocator`: interactions, bounds and memory lifetime.
- `compiler`, `compiler-selfhost`, `compiler-cold`, `seed0-diff`: stage-0, native, fixed-point and
  self-host behavior. `seed0-diff` compares the corpus against the recorded
  sha of the emitted image, so an intentional codegen change must be
  re-anchored with `tests/bootstrap/record_goldens.sh` (`ONLY=` limits it to the
  corpus leg); check that the recorded exit codes and stderr stay identical
  first, because a re-anchor is a promise about byte layout and not about
  behavior.
- `codegen-*`: emitted instruction and optimization invariants.
- `surface-audit`: for every name in `spec/target-abi.txt` (AES-NI, CLMUL,
  `net_*`, `disk_*`), reports the libraries and tests that consume it. A name
  with neither is dead surface; `--strict` fails on it. This is the gate that
  keeps the target ABI from becoming a second, unreviewed language.
- `seedbuild`, `seed-deps`, `install-check`: reproducible builds, dependencies
  and installation.
- `libs`: when the optional sibling `../seed-libs` checkout is present, runs its
  package tests and validates the `text`/`cli`/`fs` starter set through an
  installed `sortfield` project. The sibling library README lists package APIs
  and their current support limits. `seed-libs/crypto` has two gates of its own:
  `crypto/tests/differential.sd` pins output bytes against OpenSSL and
  `crypto/tests/run_gcm_bench.sd` pins cost in ns per block against the same host, because
  a fold that is correct and several times too slow still breaks the TLS path.

Use the narrowest gate while iterating, then `make gates` before treating a
compiler change as complete. `make docs` validates the language surface against
`spec/grammar.ebnf`, `spec/budget.json`, `spec/surface.txt` and test fixtures.

## Shared libraries (first slices)

A source with no `main` and at least one `pub fn` builds a shared library by
default: an x86-64 **ET_DYN** `.so` on Linux, an **MH_DYLIB** on macOS arm64 and
an **IMAGE_FILE_DLL** PE on Windows x86-64. `shared`, `shared-macos-arm64` and
`shared-windows` force each shape.

The ELF writer exports the root module's `pub fn` symbols through `.dynsym`, a
SysV hash and a `DT_SONAME`; imported `extern fn` symbols use `DT_NEEDED` plus
GLOB_DAT relocations. The Mach-O writer emits `LC_ID_DYLIB`, an export trie and
dyld bind information, and the caller signs ad hoc. The PE writer puts an
export directory at the tail of `.data`, leaves AddressOfEntryPoint zero and
keeps the base-relocation table; the executable's existing import table binds
the DLL symbol by name. An executable calls any of them through the existing
FFI path:

```sd
extern fn seed_add(a: int, b: int) -> int from "libmath.so";   // .dylib, .dll
fn main() { unsafe { print(seed_add(2, 3)); } }
```

A relative `.dylib` is a Seed library: the arm64 translator keeps the Seed
convention (x4 is the Seed stack) instead of the libSystem AAPCS shuffle. An
absolute path or a libSystem/mapped C name keeps the FFI path.

A `[package] kind = "lib"` project publishes `build/lib<name>.so.<version>`
with `lib<name>.so.<major>` and `lib<name>.so` symlinks.
`make shared-lib` is the Linux gate and `gates-fast` includes it;
`make macos-arm64-shared` is the macOS arm64 gate (skipped elsewhere);
`tests/gates/seed_shared_lib.sd` (Windows branch) is the Windows gate and `seed_gates` includes it.
The macOS image is built through `seed0`, which is also the existing arm64
smoke route. The slices are limited to root-module exports and scalar
signatures: relocated global string/Buf/List data, the Windows `seed pkg`
store/packaging path, a stable ABI and the binary store are later phases. See
[SHARED_LIBS_PLAN.md](SHARED_LIBS_PLAN.md).

### Library versioning

A shared build carries a version identity when the caller supplies it:

```sh
seedc lib.sd libmath.so lib=math@1.2.3     # ELF
seedc lib.sd libmath.1.2.3.dylib shared-macos-arm64 lib=math@1.2.3
```

- **ELF**: `DT_SONAME` is `libmath.so.1` (the major). The `kind = "lib"`
  project writes `build/libmath.so.1.2.3` and creates `libmath.so.1` and
  `libmath.so` symlinks; an app pins the ABI with
  `extern fn ... from "libmath.so.1"`.
- **Mach-O**: `LC_ID_DYLIB` is `libmath.1.dylib`; `current version` is `1.2.3`
  and `compatibility version` is `1.0.0`.
- **PE**: DLL projects publish `build/libNAME-MAJOR.dll` (the file name is the
  ABI; an app pins `from "libNAME-MAJOR.dll"`). Every PE image carries a
  VERSIONINFO resource (`FileVersion`/`ProductVersion`, `ProductName`,
  `CompanyName = Seed`), an assembly manifest: `assemblyIdentity` plus a
  `dependency` on each versioned Seed DLL, and an icon when `icon=FILE.ico`
  (or `[package].icon`) is supplied. `seed pack` writes the matching
  private-assembly manifest (`Seed.libNAME-MAJOR.dll.manifest`) next to the
  DLL, so the loader resolves it side by side.
- Executables carry the same `.seed` ABI tag as libraries on Linux, so
  `--lib-check` compares the application ABI with each library before the
  loader sees the pair.
- ELF symbol versioning is implemented: `DT_VERSYM`/`DT_VERDEF` with a base
  node (the SONAME) and a `seed-abi-N` node for every exported symbol;
  `dlvsym` can select the ABI node, and an unknown node is not found.
- `lib=NAME@MAJOR.MINOR.PATCH` combines the name and version in one mode word
  (the runtime exposes at most four arguments; the older `libver=`/`libname=`
  words remain for callers that have room). Without it, the SONAME/install
  name is the output basename (never the full path).
- ELF libraries embed `.seed` (`abi=seed-abi-1`, name, version, soname, target).
  `seedc --lib-info FILE [OUT]` prints the identity for ELF, Mach-O and PE
  images, or writes it to `OUT`.
- `seedc --lib-check IMAGE [LIB...|@LIST]` verifies that each provided library
  is required by the image (SONAME, `LC_ID_DYLIB` or PE export name), that
  every non-system dependency is covered, and, when the image carries an `abi`
  tag, that the library's tag matches it; a mismatch is refused. `@LIST` reads
  one library path per line, so the four-argument runtime limit does not cap
  the set.
- `seed.lock` records each dependency's `[package].version`; the binary store
  keys artifacts as `bin/<name>-<version>-<target>-<abi>-<digest>`.
- GNU symbol versioning is implemented for ELF libraries (`DT_VERSYM`,
  `DT_VERDEF`, a base SONAME node and a `seed-abi-N` node carrying the
  exports); a lookup for an unknown node fails.
- Still pending: a production Authenticode certificate (the pipeline and a
  self-signed gate are in place; the free open-source route and its application
  checklist are in [CODE_SIGNING.md](CODE_SIGNING.md)) and explicit per-thread
  activation contexts for plugins; private per-user assemblies already cover
  ordinary apps.
- The Windows release job (`scripts/release/seed_release_windows.sd`) packs, signs, verifies,
  installs, runs and uninstalls an app and records `release.json`;
  `tests/gates/seed_sxs_majors.sd` covers two major versions side by side.
- The generated installer verifies its own Authenticode signature before
  copying anything: a tampered setup is refused for every scope and a
  machine-wide install needs a trusted signature. `tests/gates/seed_machine.sd` exercises
  the per-user install, the tampered refusal and the machine contract, and does
  a real `/ALLUSERS` install plus per-machine SxS check on an elevated runner.

## Memory and safety contract

The normative rules are in [LANGUAGE.md](LANGUAGE.md). In brief, resources
move, copyable values copy, and scope exit performs cleanup. The runtime uses
arena allocation; `mem_live()` measures **live bytes + open files**, not object
count. Logical release and physical memory reuse are separate properties and
must be tested separately. Changes to reclamation require lifetime, aliasing,
task and mutation controls as well as a runtime measurement.

## Benchmark records

The runtime comparative and broad harnesses were retired from the tree on
2026-11-25. The comparative harness was recovered from workspace history and
re-run out of tree on 2026-12-01; [BENCHMARKS.md](BENCHMARKS.md) has that
record, the previous records and the reproduction steps.

A different, in-tree bench measures **development time** (time to deliver a
frozen specification) rather than runtime: `tests/devtime/` with
`make bench-devtime` (Seed) and `make bench-devtime-all` (C, Go, Rust, Seed).
Its 2026-12-05 record and the friction points it found are in
[BENCHMARKS.md](BENCHMARKS.md#development-time-record-2026-12-05) and
`tests/devtime/FRICTION.md`.

## Testing

Project tests are convention-based: `tests/*.sd` (exit 0) or `tests/<case>/`
with `test.sd`, `args` and `expected.*`, run by `seed test`. Library tests live
in `seed-libs` and must print exactly `ok`. [TESTING.md](TESTING.md) documents
the case format, TAP output, filtering and the `test` assertion package.

## Code documentation

Seed source uses `///` (item) and `//!` (module) comments. `seed doc` renders
them together with the Markdown guides into `build/doc`, and
`seed doc --check` validates public docs, required sections, links and guides.
See [DOCS.md](DOCS.md) and `tools/seed_doc.sd`.

## Self-hosted toolchain

The goal is C only for `seed0`, then Seed for the whole toolchain: compiler,
project commands, build, tests and release, with no `.sh`/`.ps1`. The roadmap
and the migration order are in
[SELF_HOSTED_TOOLCHAIN.md](SELF_HOSTED_TOOLCHAIN.md); script execution is the
prerequisite described in [SCRIPTING.md](SCRIPTING.md).

## Contribution rules

1. Keep the language contract, checker, stage-0 behavior and tests aligned.
2. Add positive and negative fixtures for a semantic change; retain a mutation
   control for important refusals and optimizations.
3. Preserve bootstrap, fixed-point and generated-output invariants unless the
   behavior change is intentional and its oracle is reviewed.
4. Attribute performance results to language design, compiler, backend/runtime
   or workload implementation. Record exact command, host, toolchain, outputs,
   time and RSS.
5. Update the small set of current docs; do not add a dated status report when
   the source, gate or benchmark record is the durable evidence.
