# Seed tools

This guide describes the installed `seed` command for creating, checking,
building, running and testing small projects. The project workflow is an alpha
and targets the host platform (Linux ELF or Windows PE); pass an explicit
target for cross-compilation. Builds are static by default;
programs with `extern fn` imports use the system dynamic loader and their
declared shared libraries.

## Install

The recommended path for end users is a release artifact: see
[WINDOWS.md](WINDOWS.md) for Windows and the release page for Linux/macOS.
From a checkout, install into a prefix and add its `bin` directory to `PATH`.

Linux and macOS:

```sh
make install PREFIX="$HOME/.local"
export PATH="$HOME/.local/bin:$PATH"
seed --version
```

Windows PowerShell 7:

```powershell
.\bootstrap\seed0.exe .\tools\seed\seedbuild.sd -- build .\compiler\seedc.sd --out .\.build\seedc.exe
.\bootstrap\seed0.exe .\tools\seed\seed_install.sd -- .\prefix
$env:PATH = "$PWD\prefix\bin;$env:PATH"
seed --version
```

The installer builds the compiler and installs its project/dependency helpers
under `lib/seed`. On Linux and macOS the project commands require Bash, `jq`,
`flock`, `timeout` and standard utilities. On Windows the PowerShell helpers
use native PowerShell/.NET facilities and local path dependencies only. Neither
path downloads packages or executes dependency scripts.

## Create and use a project

```sh
seed new hello
cd hello
seed check
seed build
seed run
seed test
```

`seed new NAME [DIR]` creates a project; `seed init [DIR]` adds the starter
files to an existing directory. Both create this layout:

```text
seed.toml       package name/version and local dependencies
seed.lock       resolved dependency snapshot
src/main.sd     program entry point
tests/*.sd      independent test programs
```

`seed check` checks `src/main.sd` without emitting a program. `seed build`
writes `build/NAME`; `seed run` builds and runs it, forwarding arguments after
`--` (for example, `seed run -- input.txt`). `seed test` compiles and runs each
`tests/*.sd` file; a nonzero exit fails the command. The build cache is stored
in `${XDG_CACHE_HOME:-$HOME/.cache}/seed/projects`.

A `[package]` may declare `system_requires = ["libfoo.so.1", ...]`: the
SONAMEs the built binaries load at start-up (FFI/system libraries). Both
manifest parsers accept it as a string list. `seed build`, `run`, `test`,
`check` and `pkg verify`/`install` check the declared SONAMEs of the project
and of its direct dependencies against the host (`ldconfig` plus the standard
library paths, Linux hosts only) and fail before building with the install
hint for the manager we know. `SEED_SYSREQ=warn` makes the check advisory and
`SEED_SYSREQ=off` skips it; a package built for another target is not checked
against this host. The library test runner (seed-libs) keeps its own SKIP
behavior for packages whose declared library is absent by default. On Windows
the same declaration is checked as a DLL dependency by `seed` project
commands (`check`, `build`, `run`, `test`, `pkg verify`/`install`):
`SEED_INSTALL_DEPS=yes|no|ask` (or an interactive prompt) authorizes installing
MSYS2 UCRT64 through `winget` if needed, installing `openssl`, `libsodium` and
`postgresql` through `pacman`, creating the expected DLL aliases
(`libsodium.dll`, `libssl-3-x64.dll`, `libcrypto-3-x64.dll`) and prepending
`C:\msys64\ucrt64\bin` to the command's PATH. `no` (or a declined prompt)
fails with the missing DLL list; `SEED_SYSREQ=warn` leaves it advisory and
`SEED_SYSREQ=off` skips the check. `run-tests-windows --install-deps` follows
the same authorization/install flow for the seed-libs test runner.

A project with `kind = "lib"` in `[package]` uses `src/NAME.sd` as its library
source and publishes `build/libNAME.so.VERSION`, with `libNAME.so.MAJOR` and
`libNAME.so` symlinks (the SONAME is `libNAME.so.MAJOR`); `seed run` is refused
because a library has no entry point. The compiler also treats a standalone
source with no `main` and at least one `pub fn` as a shared library by default:
an ELF `.so` on Linux x86-64, an `MH_DYLIB` on macOS arm64 and a PE DLL on
Windows x86-64. Pass `libver=MAJOR.MINOR.PATCH` (and `libname=NAME`) to pin the
version on a standalone build; the project path reads it from `seed.toml`.
A Windows `kind = "lib"` project builds `build/libNAME-MAJOR.dll` from
`[package].version`; an app pins the major with
`extern fn ... from "libNAME-MAJOR.dll"`. Every PE image embeds VERSIONINFO
(`FileVersion`/`ProductVersion`, `ProductName`, `CompanyName`). The
content-addressed source store is
still Linux-only: the Windows project tool stages dependency trees directly.
See [SHARED_LIBS_PLAN.md](SHARED_LIBS_PLAN.md).
## Packaging a Windows app

`.build\seed_pack.exe --project DIR --installer` builds the project and
writes a distribution under `DIR/dist`:

```text
NAME-VERSION-x86_64-windows/     app.exe, app-local DLLs, manifest.json (SHA-256)
NAME-VERSION-x86_64-windows.zip  portable ZIP (no installer, no registry)
NAME.iss                         generated Inno Setup script
NAME-VERSION-setup.exe           standard Windows installer (with -Installer)
```

The installer gives the usual Windows experience:

- directory page with `{autopf}\NAME` as the default;
- **"install for all users" / "only for me"** via
  `PrivilegesRequiredOverridesAllowed=dialog commandline`: all-users needs UAC
  and installs under `%ProgramFiles%`, per-user under
  `%LOCALAPPDATA%\Programs`;
- Start Menu shortcut, optional desktop icon and PATH entry;
- an uninstaller registered in **Programs and Features** (HKCU or HKLM with the
  chosen scope), with `DisplayName`, version, publisher, icon and size.

`-Exe APP.exe -Libs a.dll,b.dll` packs a prebuilt payload without a project.
The packaging step runs `seedc --lib-check` over the payload and refuses a
library the app does not import (an ABI mismatch); each shipped library's
`name`, `version`, `abi` and `target` are recorded under `libraries` in
`manifest.json`. For each versioned DLL it also writes the private-assembly
manifest `Seed.libNAME-MAJOR.dll.manifest`, which the application manifest's
`dependency` element resolves side by side.
Inno Setup is a **release-time** tool (`-Iscc PATH`, or the default per-user
install); installed apps need no Seed toolchain. `tests/gates/seed_pack_test_win.sd` covers
build → pack → per-user install → Programs and Features → run → uninstall.

`-Icon app.ico` embeds the icon in the app and uses it for the setup; a
`[package].icon` project entry does the same on `seed build`. `-Sign` signs the
payload executables/DLLs and the setup with `Set-AuthenticodeSignature`; pass
`-CertificateThumbprint` (default: the first code-signing certificate in
`Cert:\CurrentUser\My`) and `-TimestampServer` for a production release. The
manifest records the signed bytes. `tests/gates/seed_pack_test_win.sd` uses a self-signed test
certificate and asserts that a tampered copy fails verification. How to obtain
a production certificate — including the free SignPath Foundation route for
open source — is in [CODE_SIGNING.md](CODE_SIGNING.md).

For a complete release, use the job:

```powershell
.build\seed_release_windows.exe --exe build/app.exe --libs build/libname-1.dll `
  --name App --version 1.0.0 --out release `
  --cert-thumbprint <thumb> --timestamp-server <url> --expected-output "ok"
```

It runs pack → sign → verify → silent per-user install → run → uninstall and
writes `release/release.json` with each artifact's SHA-256, signer thumbprint
and verification status. `--self-signed` creates a throwaway certificate for
gates (`tests/gates/seed_release_test_win.sd`). `tests/gates/seed_sxs_majors.sd` proves two major versions
(`libname-1.dll`, `libname-2.dll`) coexist in one directory with two apps.

### Installer signature preflight and scopes

The generated installer verifies its own Authenticode signature in
`PrepareToInstall`, before any file is copied, by running a small PowerShell
helper (`Get-AuthenticodeSignature`). The signature covers the compressed
payload, so a tampered installer is refused for **every** scope:

- `Valid` (trusted chain): allowed, including `/ALLUSERS`;
- `NotSigned` or a signer that is not trusted: allowed only for a per-user
  (`/CURRENTUSER`) install; a machine-wide install is refused with
  “A machine-wide install requires a valid, trusted signature.”;
- `HashMismatch` or an unreadable signature: refused with “The installer is
  damaged or its signature is invalid. Download it again.”.

The child PowerShell resets `PSModulePath` to the Windows PowerShell module
directory so the check works even when Setup was launched from a PowerShell 7
session. `tests/gates/seed_machine.sd` covers the signed per-user install, the tampered
refusal (no files copied) and the machine contract; on an elevated runner it
imports the throwaway certificate into `LocalMachine\Root`, performs a real
`/ALLUSERS` install, runs the app and checks the per-machine SxS layout and
uninstall entry. `tests/gates/seed_machine.sd --elevate` requests that elevation through
the normal Windows UAC consent window (one confirmation) and then runs the
elevated check; without it the gate asserts the contract only.

## Local dependencies

Dependencies are local source directories. Declare them in `seed.toml` and
import their `.sd` modules by path from `src/main.sd`:

```toml
[package]
name = "hello"
version = "0.1.0"

[dependencies]
math = "src/deps/math"
```

```sd
import "deps/math/math.sd";
```

Import paths are relative to the importing file, so libraries imported from
`src/main.sd` live under `src/` (the dependency directory is
`src/deps/math`).

Then resolve and use the project as usual:

```sh
seed pkg resolve    # update seed.lock after changing the manifest or sources
seed pkg install    # copy locked sources into the local content-addressed store
seed pkg verify     # check the lock and installed store
seed build
```

Build/check/run/test require a current lock and a valid local store. If a
dependency changes, resolve it again. Import paths and dependency paths must
stay inside the project; symlinks in dependency trees are refused. The default
store is `${XDG_DATA_HOME:-$HOME/.local/share}/seed`; `SEED_STORE` can select a
different location. Installed binaries live under
`<store>/bin/<name>-<version>-<target>-<abi>-<digest>`; `install-bin` accepts
`--target TRIPLE` and `--abi ABI` (defaults `x86_64-linux` and
`seed-abi-1`).

On Windows, `pkg install` validates the lock and the local dependency trees and
stages them directly; it does not use the content-addressed store. Dependency
paths must stay inside the project, and `seed.lock` records the same file
hashes as the Linux tool.

## Scripts and single-file mode

A `.sd` file runs directly:

```sh
./hello.sd               # shebang: #!/usr/bin/env seed
seed hello.sd            # installed wrapper
seed run hello.sd a b    # explicit script mode, args forwarded
```

The first run compiles into the seed binary cache and the following runs exec
the cached binary. Scripts also get `read_line()`, `env(name)`, `eprintln()`,
`cwd()`, `chdir(path)`, and the mutable filesystem calls `mkdir(path)`,
`remove(path)`, `rename(old, new)` and `stat(path)` (-1 missing, 0 file,
1 directory, 2 other). On Linux, macOS (arm64 and x86-64) and Windows,
`process_run(argv)` runs a command with inherited stdio and returns its exit
code, `process_capture(argv)` returns stdout, `process_status()` reports the
last status, and `process_run_timeout(argv, ms)` kills a child that outlives
the deadline and returns 124. The cache is
`<cache>/seed/bin/scripts`, with `SEED_BIN` overriding the root
(`${XDG_CACHE_HOME:-$HOME/.cache}/seed` on POSIX, `%LOCALAPPDATA%\Seed` on
Windows). Entries are content-addressed over the source, its relative imports,
the compiler, the target and the flags; a `touch` does not rebuild, and an idle
entry is collected after 24 hours (`SEED_SCRIPT_TTL` seconds; `0` disables
expiry). `SEED_SCRIPT_MAX_BYTES` (default 512 MB) evicts least-recently-used
entries, `seed cache stat` reports hits/misses/compiles, and the cache refuses a
symlink or junction in its path. `seed run --clear-cache FILE.sd` starts clean.

```sh
seed cache stat
seed cache clean --all
seed hello.sd -o /tmp/hello   # compile only, no cache
```

On Windows, `seed hello.sd`, `seed run hello.sd` and `sdrun hello.sd` use
the compiled `seed_run.exe` (built from `tools/seed/seed_run.sd`) and the same cache. To associate `.sd` with the runner for
the current user (not done by the installer):

```powershell
$seed = Join-Path $env:LOCALAPPDATA 'Programs\Seed\bin\sdrun.cmd'
cmd /c assoc .sd=SeedScript
cmd /c ftype SeedScript="$seed" "%1"
```

`env(name)` returns an empty string for a missing variable on all three
targets.

For compiler-only options such as `--check`, invoke the installed compiler:
`$HOME/.local/lib/seed/seedc --check hello.sd` on Linux/macOS, or
`.\prefix\lib\seed\seedc.exe --check hello.sd` on Windows.

## Current scope

The project tool supports one entry point (`src/main.sd`), local path
dependencies, and standalone test programs. It has no registry, version
solver, workspace, package publishing, custom build scripts or test framework.
The manifest and lock format are intentionally small; see
[`tools/seed/seeddeps.sd`](../tools/seed/seeddeps.sd) for the accepted dependency rules.
