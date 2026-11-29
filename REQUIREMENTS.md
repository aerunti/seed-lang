# Requirements

This file lists what the checkout needs to build the compiler and to run its
tests. The commands for each platform are in [BUILDING.md](BUILDING.md).

## Supported hosts and emitted targets

| Host | Compiler host | Emitted programs | Status |
|---|---|---|---|
| Linux x86-64 | yes | static x86-64 Linux ELF by default; PE with `windows` | Supported; primary target |
| Windows x86-64 | yes | PE/COFF x86-64 with `windows` or `windows-gui`; ELF by default | Supported |
| macOS (x86-64 or arm64) | no supported flow | no Mach-O backend | Not supported |
| Linux or Windows ARM64 | no | no aarch64 backend | Not supported |
| Bare x86-64 | partial | freestanding/bare target | Experimental; no host build workflow |

The compiler has one x86-64 backend with an ELF layout and a PE/COFF layout.
`seedc` defaults to Linux ELF; pass the `windows` mode word to emit a PE. The
`bare` target is a freestanding subset, not a desktop/macOS target.

## Required tools

| Tool | Needed for | Linux | Windows |
|---|---|---|---|
| C11 compiler | `bootstrap/seed0` and the stage-0 chain | GCC or Clang | MinGW-w64 GCC, or a prebuilt `seed0.exe` |
| Bash 4+ | `tools/*.sh`, `tests/*.sh`, the bootstrap gate | yes | Git Bash only for the POSIX scripts; the PowerShell corpus does not need it |
| GNU make | `make -C bootstrap seed0`, the top-level gates | yes | MinGW make, or invoke GCC directly |
| `sha256sum`, `stat`, `mktemp`, `uname` | `tools/seedbuild.sh` cache keys | coreutils | Git Bash/MSYS2 for the POSIX path |
| POSIX shell utilities (`sed`, `awk`, `grep`, `find`, `cmp`, `diff`) | tests, gates and install helpers | yes | Git Bash/MSYS2 for the POSIX path |
| `jq` | `make docs`, `make budget`, spec/tooling gates | yes | optional; needed by those gates |
| PowerShell 7+ | `bootstrap/tests/run_diff.ps1`, `tests/windows_corpus.ps1` | optional | yes |
| `subst.exe` | Windows corpus absolute-path cases; built into Windows | n/a | yes |
| `gcc` on `PATH` | Windows C fixtures: `rebase_loader`, `ffi`, `net_udp` | n/a | optional; three corpus cases break without it |
| `objdump` (binutils) | `windows_corpus.ps1 -CheckInstructions` | optional | optional |
| Python 3 | `tools/win64_dis.py` and a few developer checks | optional | optional |
| OpenSSL 3 (runtime/dev) | HTTPS/TLS tests and `seed-libs/crypto` integration | optional | optional; DLLs must be beside the executable or on the DLL search path |

`seedbuild.sh` itself does not require Python. Python is not on the required
build path; it is used by optional analysis tools and some library tests.

## Sibling library checkout

The compiler, `bootstrap/` and the hello-world path do **not** need the
libraries. The following need the sibling `../seed-libs` checkout:

- `make libs`;
- `tests/seedc_net.sh` and the Windows HTTP/DNS corpus cases;
- `surface_audit.sh --strict` when it checks library consumers;
- the `sortfield` installed-project consumer.

The repository expects `../seed-libs`, the name reserved for the library
rewrite. The older workspace library checkout is not used by this tree. A temporary
junction or symlink to an existing library tree is acceptable for local test
runs; do not commit it.

## Target-specific notes

- **Linux:** the native gates produce and run static x86-64 ELF programs.
  OpenSSL 3 is required only for the HTTPS/TLS integration gates. `make gates`
  is the full suite; `make gates-fast` is the routine subset.
- **Windows:** PowerShell 7 is required; Windows PowerShell 5.1 cannot run the
  corpus because the scripts use `ProcessStartInfo.ArgumentList`. The corpus
  uses `subst` for Unix-style absolute paths; restricted terminals may mark
  those cases skipped. `beneath` and `task_directory_services` also need a
  session that permits the junction/isolated-directory setup. The C fixtures
  need `gcc` on `PATH`.
- **macOS:** there is no Mach-O emitter and no supported macOS test path.
  Building the C bootstrap with Clang is not a supported product target; use a
  Linux or Windows VM/container to run the compiler and its outputs.
- **ARM64:** there is no aarch64 backend. x86-64 is the only code-generation
  target in this checkout.

## Versions used for the reference measurements

The measurements in [BUILDING.md](BUILDING.md) were taken on Windows x86-64
with PowerShell 7.7.0 and a prebuilt stage-0 `seed0.exe`; the project build
records use GCC 16.2.0 on the Linux toolchain host. No exact version pins are
enforced by the build scripts beyond C11 and Bash 4+.

## Repository size

The source checkout is small: about 2.5 MB of tracked files and about 1 MB of
new `.git` history after the reconstruction. Build caches, `build/`,
`.build/`, `.seed-cache/`, `bin/`, `target/`, `dist/` and compiler outputs are
ignored and are never part of the repository.
