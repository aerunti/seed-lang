# Windows x86-64

Status: **supported subset (beta)**, not full parity. This page is the single
Windows quickstart; the support levels are in
[PLATFORMS.md](PLATFORMS.md#support-levels) and the known gaps in
[WINDOWS_SUPPORT.md](WINDOWS_SUPPORT.md). Use **PowerShell 7**; the release and
the build path do not need Git Bash or MSYS2.

## Install from a release (recommended)

The installer verifies the download, unpacks it under `%USERPROFILE%\.seed`
and handles the signing certificate (below):

```powershell
Invoke-WebRequest -UseBasicParsing https://raw.githubusercontent.com/aerunti/seed-lang/main/tools/install.ps1 -OutFile install.ps1
powershell -ExecutionPolicy Bypass -File .\install.ps1
```

It asks once whether to trust the project's signing certificate when the
release is signed with the self-signed alpha certificate: without that, Smart
App Control (on by default in new Windows 11 installs) blocks the compiler.
Use `-NoRoot` to skip the prompt, `-Yes` for an unattended install. Open a new
terminal afterwards so `PATH` and `SEED_ROOT` are picked up.

To install by hand instead:

1. Download `seed-<version>-windows-x86_64.zip` from
   [GitHub Releases](https://github.com/aerunti/seed-lang/releases) or
   `https://seed-lang.com/downloads/`.
2. Check the archive against `SHA256SUMS`:

   ```powershell
   Get-FileHash .\seed-0.1.2-alpha-windows-x86_64.zip -Algorithm SHA256
   ```

3. Expand it under your user profile, for example:

   ```powershell
   Expand-Archive .\seed-0.1.2-alpha-windows-x86_64.zip `
     -DestinationPath "$env:LOCALAPPDATA\Programs\Seed"
   ```

4. Put the `bin` directory on `PATH` and point `SEED_ROOT` at the library
   directory (the dispatcher reads it when `PATH` runs `seed.exe`):

   ```powershell
   $env:PATH = "$env:LOCALAPPDATA\Programs\Seed\bin;$env:PATH"
   $env:SEED_ROOT = "$env:LOCALAPPDATA\Programs\Seed\lib\seed"
   seed --version
   ```

The release contains the compiler, so **no C compiler is required** to use it.

## First program

Create `hello.sd`:

```sd
fn main() {
  print("hello, world");
}
```

Build and run:

```powershell
seed .\hello.sd -o .\hello.exe
.\hello.exe
```

Without `-o`, the wrapper writes the binary next to the source:
`seed .\examples\01_hello.sd` writes `examples\01_hello.exe`.

## Build from source

You need PowerShell 7 and a C11 compiler. Install MinGW-w64 with winget, then
put its `bin` directory on `PATH`:

```powershell
winget install --id BrechtSanders.WinLibs.POSIX.UCRT --exact
$gcc = Get-ChildItem "$env:LOCALAPPDATA\Microsoft\WinGet\Packages" `
  -Recurse -Filter gcc.exe | Select-Object -First 1
$env:PATH = "$($gcc.Directory.FullName);$env:PATH"
gcc --version
```

Build and install the toolchain into a prefix:

```powershell
.\bootstrap\seed0.exe .\tools\seed\seedbuild.sd -- build .\compiler\seedc.sd --out .\.build\seedc.exe
.\bootstrap\seed0.exe .\tools\seed\seed_install.sd -- .\prefix
$env:PATH = "$PWD\prefix\bin;$env:PATH"
seed --version
seed .\examples\01_hello.sd -o .\hello.exe
.\hello.exe
```

If you only need the compiler binary:

```powershell
.\bootstrap\seed0.exe .\tools\seed\seedbuild.sd -- build .\compiler\seedc.sd `
  --out .\.build\seedc.exe --cache .\.build\seed-cache
.\.build\seedc.exe .\examples\01_hello.sd .\hello.exe windows
```

## Projects

```powershell
seed new hello-project
cd hello-project
seed check
seed build
seed run
seed test
```

A project has `seed.toml`, `seed.lock`, `src/main.sd` and `tests/smoke.sd`;
`seed build` writes `build\<name>.exe`. See [TOOLS.md](TOOLS.md) for the
commands and the manifest format.

## Libraries

The libraries live in
[`seed-libs`](https://github.com/aerunti/seed-libs). A **single-file** build can
import a sibling checkout directly:

```sd
import "../seed-libs/text/src/text.sd";
```

A **project** build keeps imports inside the project. Vendor the package under
`src/deps` and declare it:

```powershell
mkdir src\deps -Force
Copy-Item -Recurse ..\seed-libs\text src\deps\text
```

```toml
[dependencies]
text = "src/deps/text"
```

```sd
import "deps/text/src/text.sd";
```

Then `seed pkg resolve`, `seed pkg install` and `seed build`. There is no
registry or `seed pkg add` yet; see [TOOLS.md](TOOLS.md#dependencies).

## Troubleshooting

- **`seed` opens a script or fails with an execution-policy error** in Windows
  PowerShell 5.1: use `seed.cmd` (it invokes PowerShell 7 with `Bypass`), not
  bare `seed`. The supported shell is PowerShell 7.
- **`seedc: line 1: expected 'fn'`**: only older compiler builds reject a
  UTF-8 BOM; current builds skip it. Check that the file really starts with Seed
  source (`fn ...`) and is not empty.
- **`gcc` not found when building from source**: run `where.exe gcc`; add the
  directory reported by the winget package to `PATH` as shown above.
- **A machine-wide install is refused**: the installer requires a trusted
  Authenticode signature for `/ALLUSERS`; see
  [CODE_SIGNING.md](CODE_SIGNING.md). A per-user install is allowed for a
  self-signed build.
- **`hello.exe` not found**: the default output is next to the source
  (`examples\01_hello.exe`); pass `-o .\hello.exe` to choose the name.

## Tests

```powershell
.\.build\seed_gates.exe --skip-diff --skip-corpus --skip-http-signal
```

The corpus uses `gcc` for three C fixtures and the staged path for the
Unix-style absolute-path cases; see [BUILDING.md](../BUILDING.md). The full
run also covers the Inno installer, the release job and the machine preflight;
they need Inno Setup and an interactive desktop. Hosted CI uses
`-SkipInstaller` and keeps the compiler, shared-library and side-by-side gates.
