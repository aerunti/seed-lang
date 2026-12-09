---
title: "Install Seed"
description: "Download the current alpha release or build the compiler from source."
weight: 10
---

Seed is distributed as a portable toolchain archive for Linux x86-64 and
Windows x86-64. The archive contains the compiler, the `seed` wrapper, the
stage-0 interpreter, docs, examples and the spec. **No C compiler is needed to
use a release.**

The current release is **{{< param "version" >}}**. Downloads and checksums are
on the [releases page](/releases/) and on
[GitHub]({{< param "releases" >}}).

## Quick install (Linux x86-64, macOS arm64)

`tools/install.sh` detects the platform, downloads the current release,
verifies its SHA-256 against `SHA256SUMS` and unpacks it under `~/.seed`
(`SEED_HOME` overrides the prefix):

```sh
curl -fsSLO https://raw.githubusercontent.com/aerunti/seed-lang/main/tools/install.sh
sh install.sh
export PATH="$HOME/.seed/bin:$PATH"
seed --version
```

A specific release is `SEED_VERSION=0.1.4-alpha sh install.sh`. Re-running the
script upgrades in place; to uninstall, remove `~/.seed` and its `bin` entry
from `PATH`.

Windows (PowerShell), with the same checksum check:

```powershell
Invoke-WebRequest -UseBasicParsing https://raw.githubusercontent.com/aerunti/seed-lang/main/tools/install.ps1 -OutFile install.ps1
.\install.ps1
```

The Inno installer described in the Windows quickstart remains the option for
a machine-wide install.

## Linux x86-64

```sh
curl -LO https://seed-lang.com/downloads/latest/seed-0.1.4-alpha-linux-x86_64.tar.gz
curl -LO https://seed-lang.com/downloads/latest/SHA256SUMS
sha256sum -c SHA256SUMS
tar xzf seed-0.1.4-alpha-linux-x86_64.tar.gz
export PATH="$PWD/bin:$PATH"
seed --version
```

Create `hello.sd`:

```sd
fn main() {
  print("hello, world");
}
```

```sh
seed hello.sd -o hello
./hello
```

## Windows x86-64

Use **PowerShell 7**. The release does not need MinGW or Git Bash.

```powershell
$zip = "seed-0.1.4-alpha-windows-x86_64.zip"
Invoke-WebRequest "https://seed-lang.com/downloads/latest/$zip" -OutFile $zip
Expand-Archive $zip -DestinationPath "$env:LOCALAPPDATA\Programs\Seed"
$env:PATH = "$env:LOCALAPPDATA\Programs\Seed\bin;$env:PATH"
seed --version
```

```powershell
seed .\hello.sd -o .\hello.exe
.\hello.exe
```

See the [Windows quickstart](/docs/windows/) for troubleshooting, the
from-source MinGW path, projects and library vendoring.

## Build from source

Linux and macOS:

```sh
make -C bootstrap seed0
make install PREFIX="$HOME/.local"
export PATH="$HOME/.local/bin:$PATH"
seed --version
```

Windows (PowerShell 7):

```powershell
winget install --id BrechtSanders.WinLibs.POSIX.UCRT --exact
# add the mingw64\bin directory reported by winget to PATH
pwsh -NoProfile -File .\tools\seedbuild.ps1 build .\compiler\seedc.sd --out .\.build\seedc.exe
.\bootstrap\seed0.exe .\tools\seed\seed_install.sd -- .\prefix
$env:PATH = "$PWD\prefix\bin;$env:PATH"
seed --version
```

The full Windows instructions are in the
[repository](https://github.com/aerunti/seed-lang/blob/main/docs/WINDOWS.md).

## Verify a download

Every release records a SHA-256 for each archive in `SHA256SUMS` and
`release.json`. Verify before running:

```sh
sha256sum -c SHA256SUMS
```

```powershell
Get-FileHash .\seed-0.1.4-alpha-windows-x86_64.zip -Algorithm SHA256
```

The alpha artifacts are **unsigned**; Windows SmartScreen may warn and a
machine-wide install is refused until a trusted certificate is configured.
See [code signing](/signing/).

## Upgrade and uninstall

Replace the extracted directory with the new archive; the toolchain is
self-contained and does not write outside its prefix and the project
directories. To uninstall, remove the extracted directory and its `bin` entry
from `PATH`. Projects keep their own `seed.toml`, `seed.lock` and build output.
