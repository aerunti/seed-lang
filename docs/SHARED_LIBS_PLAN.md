# Shared Seed libraries — plan

**Status:** proposal, 2026-11-30. This is a design and delivery plan, not a
support claim. Nothing here is scheduled until a phase is accepted with its
gates.

## 1. Goal

Make **shared Seed libraries the default**:

- a library package builds one shared artifact per target and ABI;
- executables link that artifact and do not embed a private copy of the library;
- one installed file and one mapped copy serve every executable that uses the
  same `(library, version, target, ABI)` tuple;
- the source tree remains the root of trust and the fallback;
- a static, self-contained executable is an **explicit exception**
  (`--static`), not the default.

The primary consumer is disk and memory sharing: ten small tools that use the
same `text`, `fs` and `http` libraries should install one copy of each library,
not ten copies inside ten executables. The same store then makes a binary
artifact reusable across projects and machines.

### Implementation status (2026-11-30)

Three slices are landed:

**Linux x86-64** — a source with no `main` and at least one `pub fn` builds
an **ET_DYN** `.so` by default (`seedc ... shared` forces the mode). The writer
exports the root module's `pub fn` symbols through `.dynsym`, a SysV hash and
`DT_SONAME`, and imports `extern fn` symbols through `DT_NEEDED` + GLOB_DAT. An
executable links it through `extern fn ... from "libNAME.so"`. A
`[package] kind = "lib"` project publishes `build/libNAME.so`. `make shared-lib`
(and `gates-fast`) proves the library, the dynamic dependency, the SONAME, the
exported hash and the runtime output.

**macOS arm64** — the same no-`main`/`pub fn` policy builds an **MH_DYLIB**
(`shared-macos-arm64` forces it), with `LC_ID_DYLIB`, a dyld export trie and
bind information, and ad-hoc signing by the caller. An executable links it
through `extern fn ... from "libNAME.dylib"`; the translator classifies a
relative `.dylib` as a Seed library and keeps the Seed calling convention
(x4 is the Seed stack), while libSystem/FFI imports keep the AAPCS shuffle.
`make macos-arm64-shared` builds, signs, links and runs the pair on a Mac.
The macOS image is produced through `seed0`; the native `seedc` Mach-O route
is not a supported build path (this predates the slice).

**Windows x86-64** - the same no-`main`/`pub fn` policy builds an
**IMAGE_FILE_DLL** PE (`shared-windows` forces it) with an export directory at
the tail of `.data`, AddressOfEntryPoint zero, and the existing base-relocation
table so the loader can move it. An executable imports it through
`extern fn ... from "libNAME.dll"`; the existing PE import machinery resolves
the symbol by name, and the loader finds the DLL beside the executable.
`tests/shared_lib.ps1` (included in `tests/gates.ps1`) builds the DLL, reads
the PE headers, links an executable and runs the pair.

`tools/seed_pack.ps1` turns a built app into the end-user distribution: an
app-local payload with a SHA-256 manifest, a portable ZIP, and (with
`-Installer`) an Inno Setup installer with a directory page, an all-users /
current-user choice and a Programs and Features uninstall entry. The installer
is a release-time wrapper around the same payload; installed apps do not need
the Seed toolchain. `tests/pack.ps1` covers install, registry entry, run and
uninstall.

**Versioning (landed).** `libver=MAJOR.MINOR.PATCH` (with `libname=NAME`) gives
the artifact an ABI identity: the ELF `DT_SONAME` is `libNAME.so.MAJOR`, the
Mach-O `LC_ID_DYLIB` is `libNAME.MAJOR.dylib` with `current version` from the
package version and `compatibility version` from the major, and a Windows
library project publishes `libNAME-MAJOR.dll` with a VERSIONINFO resource
(`FileVersion`/`ProductVersion` `MAJOR.MINOR.PATCH`, `ProductName`) and an
assembly manifest (`assemblyIdentity` plus a dependency on each versioned Seed
DLL, with a `Seed.libNAME-MAJOR.dll.manifest` private assembly written by
`seed pack`). ELF executables and libraries embed `abi=seed-abi-N` in `.seed`,
so `--lib-check` refuses a library from another ABI. ELF libraries also carry
GNU symbol versions (`DT_VERSYM`/`DT_VERDEF`, base SONAME node plus a
`seed-abi-N` node). A `kind = "lib"` project publishes `libNAME.so.VERSION` plus the
major/unversioned symlinks, and `seed.lock` records each dependency's package
version. Without `libver` the SONAME/install name is the output basename, never
the path. `--lib-info` reads the identity back; `--lib-check` refuses a library
the image does not import or whose ABI does not match. Installed binaries are
keyed `bin/NAME-VERSION-TARGET-ABI-DIGEST`.

A custom installer engine (own UI, elevation, rollback and ARP) is **deferred**.
Inno Setup is a release-time dependency only: it is not shipped with the app and
does not run on the user's machine after installation. The native path stays
`seed pack` for the payload/ZIP and `seed install` for store-managed installs.

Still narrow: root-module exports, scalar signatures, no relocated global
string/Buf/List data in a library, no Windows `seed pkg` store/packaging path,
no Authenticode and no stable C ABI. Versioning covers the artifact/ABI
identity (SONAME, install name, PE VERSIONINFO and assembly manifest, `.seed`
ABI tag, GNU symbol versions), the `--lib-info`/`--lib-check` tooling and the
versioned binary-store key. Windows images also embed an icon when one is
supplied, and `seed pack -Sign` signs the payload and setup (a self-signed
certificate covers the gate). `tools/release_windows.ps1` runs the whole
release (pack → sign → verify → install → run → uninstall) and records
`release.json`; `tests/sxs_majors.ps1` proves two major versions coexist side
by side. The generated installer verifies its own signature before copying
anything (tampered setups are refused; machine installs need a trusted chain),
covered by `tests/machine.ps1`. Still pending: a production Authenticode
certificate and explicit
per-thread activation contexts for plugins. The
macOS call path
classifies an import by library name: a relative `.dylib` is a Seed library and
keeps the Seed convention, while an absolute path or a libSystem/mapped C name
keeps the FFI convention. A C library referenced by a relative path must
therefore be given as an absolute path until the import ABI is explicit in the
declaration.

## 2. Why this is a language decision, not only a package-manager decision

Seed currently compiles a whole program:

- `import` is textual and the compiler flattens the modules into one program;
- there is no object, archive, shared-library or link format for Seed code;
- there is no stable ABI for functions, types, resources, `Result`, `List`,
  `Map`, `Buf`, `bytes`, `file`, drop glue or the runtime;
- the compiler owns the image writer and Seed-only programs do not invoke an
  external linker;
- `seed-libs` is a source monorepo; the store holds source trees, not compiled
  artifacts.

A shared library needs a boundary that survives across a process image. That
boundary is an **ABI plus a runtime contract**, not a file extension. The plan
therefore starts with separate compilation and an ABI, then adds the platform
loaders.

## 3. Current state and what already helps

| Area | Today |
|---|---|
| Compilation | textual imports; whole-program compile; no separate objects |
| Linux output | static x86-64 ELF by default; `extern fn` opts into the dynamic loader and named system libraries |
| Windows output | PE/COFF console or GUI; FFI imports system DLLs |
| macOS output | dynamic Mach-O with `libSystem`; ad-hoc signature; no Seed `.dylib` |
| Bare | freestanding; no dynamic loader |
| Namespaces | imports flatten; duplicate names are an error; `pub` exists but module visibility is still being completed |
| ABI | compiler-internal layouts; no versioned library ABI |
| Packaging | `seed.toml` local paths, `seed.lock` source hashes; source store on Linux/macOS; Windows stages local trees |
| Versioning | `version` field exists but no semver resolution or registry |
| LIR | L0–L4 lowering exists and is the natural compiler-owned module format |

The useful foundations already present are the LIR, the target descriptors and
the existing image writers. The missing piece is the layer between "one
program" and "one image": a module boundary with symbols, relocations, a
runtime contract and a linker.

## 4. Contract to decide before code

### 4.1 Library ABI

A shared library must export a stable, versioned contract:

- calling convention and register/stack rules per target;
- symbol mangling and visibility (`pub` exported, internals hidden);
- layout of `Result`, `Option`, `List`, `Map`, `Buf`, `bytes`, `file` and user
  resources;
- drop glue and ownership transfer across the boundary;
- `ref` rules: a borrow does not escape the call;
- error and panic policy: no unwinding across a library boundary; recoverable
  errors use `Result`, fatal errors use the runtime abort path;
- ABI version (`seed-abi-N`) and package version;
- target triple and profile (default/opt, debug/release, flags).

**Recommendation:** a Seed-native ABI for Seed-to-Seed libraries, with a narrow
C ABI shim for FFI and plugins. A C-only ABI would lose `Result`, resources and
drop glue; a Seed-only ABI without a C shim would make integration harder.

### 4.2 Runtime

The runtime owns the arena, the per-thread desk, the task registry, `mem_live`
and the panic path. If each library embeds its own runtime, two libraries can
disagree about the allocator and counters.

**Recommendation:** one shared `libseedrt` per process and ABI version, linked
by every shared library and executable. Static builds embed exactly one copy.
The runtime is versioned with the ABI.

### 4.3 Namespaces and symbols

The current flattening cannot survive a shared boundary. Each exported symbol
needs an identity that includes the package, the version and the ABI. Internal
functions stay hidden. The linker must reject duplicate or ambiguous symbols
instead of silently choosing one.

### 4.4 Versioning

- Package semver and an exact lock entry.
- ABI version separate from package version.
- Linux `SONAME`, Windows DLL name, macOS `install_name` / `@rpath`.
- Compatibility policy: which changes require a new ABI, which keep it.
- Yank and revocation policy for published artifacts.
- Source hash and binary hash recorded together.

### 4.5 Default policy

- `kind = "lib"` builds a shared library by default.
- `kind = "bin"` links shared libraries by default.
- `seed build --static` embeds the closure into one executable.
- Bare and iOS follow their platform rules below; they are documented
  exceptions, not silent fallbacks.

## 5. Toolchain architecture

```text
source
  -> parser / checker
  -> LIR module (symbols, types, relocations, drop glue, ABI metadata)
  -> linker
  -> shared library or executable image
```

### 5.1 Separate compilation

`seedc` must be able to emit a **library module**, not only a whole program. The
module carries:

- exported and imported symbols;
- type and layout metadata;
- relocations and patch sites;
- resource/drop metadata;
- ABI and target identity;
- optional LIR for link-time optimization.

The first implementation can use the existing LIR as the module format. A
platform object format (ELF relocatable, COFF, Mach-O object) is a later
escape hatch for an external linker, not the default.

### 5.2 Linker

A compiler-owned linker keeps the Seed promise that Seed-only programs do not
require an external linker, Xcode or the Apple SDK. It consumes modules and
emits:

- ELF shared objects and executables;
- PE/COFF DLLs and executables with import libraries;
- Mach-O dylibs and executables with dyld bind information.

The external-linker mode remains the escape hatch for C libraries and
frameworks.

### 5.3 PIC/PIE and relocations

Shared libraries require position-independent code:

- x86-64: RIP-relative addressing, GOT/PLT, local/global relocations;
- arm64: ADRP/ADD, GOT, branch relocations;
- TLS for the per-thread desk;
- symbol visibility and interposition rules.

The macOS x86-64 target is currently a non-PIE low image; a dylib requires PIC,
so this is a prerequisite for that platform.

### 5.4 Runtime sharing

`libseedrt` is a shared library with the same ABI discipline. It owns:

- allocator/arena and `mem_live`;
- per-thread desk and stack floor;
- task registry and join state;
- panic/abort entry;
- startup hooks used by the entry stub.

The executable and every library link the same runtime ABI. A mixed-ABI
process is refused at load/link time.

## 6. Binary and source stores

Two stores, as proposed:

```text
seed-store-src/   source trees, content-addressed
seed-store-bin/   shared libraries, LIR modules and optional static archives
```

### 6.1 Source store

- Root of trust, audit and fallback.
- Same lock hashes as today.
- Required for `--source-only`, platforms without a binary, and reproducible
  rebuilds.

### 6.2 Binary store

Key:

```text
(name, version, source_hash,
 target, compiler_id, abi_version,
 profile, flags, runtime_version)
```

Contents:

- the shared library image for the target;
- optional LIR module for link-time optimization;
- optional static archive for `--static`;
- metadata: exports, ABI, dependencies, signature, provenance, SBOM.

### 6.3 Lockfile

```toml
[dependencies.text]
version = "0.2.0"
source = "sha256:..."

[dependencies.text.binary."x86_64-linux"]
abi = "seed-abi-1"
compiler = "seedc-0.2.0"
profile = "default"
hash = "sha256:..."
url = "https://.../text-0.2.0-x86_64-linux-seed-abi-1.tar.zst"
```

The lock is the authority. The registry supplies blobs and metadata; the source
store remains the fallback.

### 6.4 Distribution

- Do not put binary artifacts in Git.
- Publish release assets or registry blobs per target and ABI.
- Sign artifacts and record hashes/provenance.
- Keep the source tarball available for audit, even when a binary is preferred.
- `--binary-only` fails if no compatible artifact exists; it never silently
  falls back.

## 7. Platform matrix

| Target | Shared format | Loader / deployment work | Status |
|---|---|---|---|
| Linux x86-64 | ELF `.so` | PIC, `.dynsym`, `SONAME`, version script, `RPATH`/`RUNPATH`, `RELRO` | **First slice landed** (ET_DYN, pub exports, GLOB_DAT imports, project kind=lib, gate) |
| Windows x86-64 | PE `.dll` | export table, import library, relocations, DLL search order, Authenticode | **Third slice landed** (export directory, zero entry, base relocations, import-by-name, gate); `seed pack` adds a portable ZIP and an Inno Setup installer with folder/scope choice and ARP uninstall. Store, Authenticode and DLL search policy pending |
| macOS arm64 | Mach-O `.dylib` | `LC_ID_DYLIB`, export trie, dyld bind, `install_name`, `@rpath`, codesign, notarization, hardened runtime | **Second slice landed** (MH_DYLIB, export trie, bind, Seed-call ABI, ad-hoc signing, gate); install_name/rpath/notarization pending |
| macOS x86-64 | Mach-O `.dylib` | same, plus PIC/PIE work and Intel validation | With macOS arm64 |
| Linux arm64 | ELF `.so` | aarch64 backend and PIC first | After arm64 backend |
| Windows arm64 | PE `.dll` | aarch64 backend and PE relocations | After arm64 backend |
| Android arm64/x86-64 | ELF `.so` | bionic, JNI, APK packaging, signing | Vertical slice |
| iOS arm64 | signed framework/dylib | signed embedded frameworks only; no arbitrary loading | Exception; static or framework |
| Bare x86-64 | none | no dynamic loader | Static only |

## 8. Delivery phases

### Phase 0 — Contract and inventory

**Deliverables**

- ABI document: calling convention, layouts, drop glue, error/panic, versioning.
- Symbol/mangling and visibility rules.
- Runtime boundary: `libseedrt` ownership and version.
- Target matrix and static-exception policy.
- Acceptance tests and measurement protocol.

**Gate**

- Reviewed decision record; no code until the contract is accepted.

### Phase 1 — Module identity and namespaces

**Deliverables**

- Enforce `pub` and module visibility.
- Package/version symbol identity; hidden internals.
- Duplicate/ambiguous symbol diagnostics.
- LIR module identity and metadata.

**Gate**

- Private symbols are not exported; duplicate names are refused; docs updated.

### Phase 2 — Separate compilation and linker foundation

**Deliverables**

- `seedc` emits a library module.
- A compiler-owned linker links modules into a program.
- Static archives/objects as an internal stepping stone.
- Build cache keyed by module identity.

**Gate**

- Compile a library once, link two different executables, and do not recompile
  the library source. Static archive tests pass.

### Phase 3 — PIC/PIE and shared runtime

**Deliverables**

- Position-independent code for x86-64 and arm64.
- GOT/PLT, relocations, TLS.
- `libseedrt` shared runtime; one copy per process.
- Cross-boundary ownership, drop, `Result` and `mem_live` tests.

**Gate**

- Two libraries and an executable share one runtime; resources are dropped
  once; `mem_live` returns to zero; mixed-ABI load is refused.

### Phase 4 — Linux ELF shared libraries by default

**Deliverables**

- ELF `.so` writer, `SONAME`, version script, `RPATH`/`RUNPATH`, `RELRO`.
- `seed build` links shared libraries by default.
- `seed build --static` embeds the closure.
- Store installs one shared library per tuple.

**Gate**

- `ldd` shows the shared dependency; ten executables share one installed file
  and one mapping per process; `du`/`stat`/`/proc/<pid>/maps` evidence recorded;
  static mode still passes the corpus.

### Phase 5 — Windows PE DLLs by default

**Deliverables**

- PE `.dll` writer, export table, import library, relocations, `DllMain`,
  TLS, safe DLL search, Authenticode.
- `seed build` links DLLs by default; `--static` remains.
- Store layout for Windows.

**Gate**

- `dumpbin /dependents` shows the DLL; two executables share one DLL; loader
  error paths are tested; static mode works.

### Phase 6 — macOS dylibs by default

**Deliverables**

- Mach-O `.dylib` writer, `LC_ID_DYLIB`, export trie, dyld bind,
  `install_name`, `@rpath`, code signing, hardened runtime, notarization.
- PIC/PIE for macOS x86-64.
- Store layout for both macOS targets.

**Gate**

- `otool -L` shows the dylib; `codesign --verify` passes; Gatekeeper/notarization
  documented; two executables share one dylib; static mode works.

### Phase 7 — Versioning, registry and binary store

**Deliverables**

- Semver resolution and exact lock entries.
- Source and binary stores with the tuple key.
- Registry/index, signatures, provenance, SBOM, yank.
- `--source-only`, `--binary-only`, `--refresh`.
- Cross-platform lock compatibility.

**Gate**

- A lock generated on Linux installs/links on Windows/macOS when a compatible
  artifact exists; missing or mismatched artifacts fail with a clear message;
  source fallback works; signatures verify.

### Phase 8 — Platform expansion

**Deliverables**

- Linux arm64 and Windows arm64 after the backend exists.
- Android ELF `.so` with bionic/JNI/APK signing.
- iOS policy: signed embedded frameworks or static; no arbitrary dynamic
  loading.
- Bare: static only.

**Gate**

- Each target has compiler, runtime, libraries, installation, loader and a real
  consumer; compile-only is not support.

### Phase 9 — Migration and release

**Deliverables**

- Update `seed-libs` packaging and release artifacts.
- Update examples, `seed-apps`, docs, CI and gates.
- Keep a static corpus gate; record the new default.
- Deprecation/transition notes for existing static consumers.

**Gate**

- Existing corpus and library suites pass in both shared and static modes;
  docs and `seed --version`/TOOLS agree; release evidence recorded.

## 9. Acceptance criteria

A shared-library default is accepted only when all of these hold:

1. `seed build` of a `kind = "bin"` project produces a dynamic dependency on
   the declared libraries; `ldd`, `otool -L` or `dumpbin /dependents` shows it.
2. Ten executables using the same library version install **one** library file
   and map **one** copy per process; evidence includes `du`, `stat`,
   `/proc/<pid>/maps`, `vmmap` or `Get-Process` module lists.
3. `libseedrt` is one copy per process; allocator, `mem_live`, drop and task
   state are consistent across the boundary.
4. A missing/mismatched ABI, target, profile or runtime is refused at link or
   load time with an actionable message.
5. `seed build --static` produces a self-contained executable and passes the
   same behavioral gates.
6. Source and binary hashes, signatures and provenance are recorded; the source
   fallback is tested.
7. Startup, disk, RSS and build time are measured against the static baseline;
   a regression is recorded, not hidden.
8. Linux, Windows and macOS gates are green on their supported subsets; bare
   and iOS exceptions are documented.
9. The existing static corpus, macOS libSystem and FFI behavior remain green.

## 10. Risks and mitigations

| Risk | Mitigation |
|---|---|
| ABI churn during alpha | ABI version in every artifact; exact compiler/ABI key; static fallback |
| Duplicate runtime state | One `libseedrt`; mixed-ABI load refused |
| Loader/security surface | Signed artifacts, hash pinning, safe search paths, no current-directory loading |
| Startup cost | Measure; keep static option; lazy binding policy per target |
| No cross-library inlining | Keep LIR modules in the binary store for link-time optimization; measure |
| macOS signing/notarization | Compiler-owned ad-hoc signatures now; release signing/notarization later |
| Windows DLL search/hijacking | Unique names, signed DLLs, explicit search policy |
| iOS restrictions | Signed embedded frameworks or static; no arbitrary loading |
| Bare has no loader | Static only; document the exception |
| Source unavailable for audit | Keep source tarball and hashes in the registry/lock |
| Debugging across libraries | Separate debug info and source mapping; document tooling |
| Two implementations of the store | One schema; Linux/macOS shell and Windows PowerShell share the canonical JSON/digest tests |

## 11. Open decisions

1. Seed-native ABI vs C ABI vs both. **Recommendation:** Seed-native plus a C shim.
2. LIR module vs platform object files. **Recommendation:** LIR first; platform
   objects for the external-linker escape hatch.
3. Compiler-owned linker vs external linker. **Recommendation:** compiler-owned
   default, external linker escape hatch.
4. Shared `libseedrt` vs per-library runtime. **Recommendation:** one shared
   runtime per process.
5. Default shared in alpha, or opt-in until the ABI stabilizes?
   **Recommendation:** make it the default once phases 1–4 are green; keep
   `--static` and source fallback from the first slice.
6. Symbol versioning on Linux, DLL naming on Windows, `install_name` policy on
   macOS.
7. ABI stability window and yank policy.
8. Binary-store trust model: project-owned registry, GitHub releases, or both.
9. How `seed-libs` publishes per-target artifacts and who signs them.
10. Whether the binary store distributes LIR, machine code, or both.

## 12. Non-goals

- A stable ABI before the contract and the versioning policy are accepted.
- Arbitrary dynamic loading on iOS or bare metal.
- Replacing the C ABI or the existing FFI escape hatch.
- Binary-only distribution with no source/provenance available.
- Putting binary artifacts in the Git repository.
- Claiming platform support from a compiler-only or loader-only test.

## 13. References

- [PLATFORMS.md](PLATFORMS.md) — target matrix, support levels and the
  `seed-libs` boundary.
- [DEVELOPMENT.md](DEVELOPMENT.md) — compiler layout, LIR, backends and gates.
- [DECISIONS.md](DECISIONS.md) — current design constraints, including the
  no-external-linker default.
- [TOOLS.md](TOOLS.md) — local dependencies, lock and store behavior.
- `compiler/lir.sd`, `compiler/encode.sd`, `compiler/target*.sd` — the module
  and image layers this plan extends.
- `tools/seed/seeddeps.sd`, `tools/seed_project.ps1` - the source store and the
  Windows local-path staging.
- [seed-libs/README.md](https://github.com/aerunti/seed-libs/blob/main/README.md)
  — package layout, platform limits and the library side of the boundary.
