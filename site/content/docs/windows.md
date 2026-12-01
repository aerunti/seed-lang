---
title: "Windows x86-64"
description: "Install the Seed release or build it from source on Windows with PowerShell 7."
weight: 10
---

Windows x86-64 is a **supported subset (beta)**. Use PowerShell 7; the release
does not need MinGW, Git Bash or MSYS2. The canonical page is
[`docs/WINDOWS.md`](https://github.com/aerunti/seed-lang/blob/main/docs/WINDOWS.md).

## Install from the release

```powershell
$zip = "seed-0.1.2-alpha-windows-x86_64.zip"
Invoke-WebRequest "https://github.com/aerunti/seed-lang/releases/download/v0.1.2-alpha/$zip" -OutFile $zip
Expand-Archive $zip -DestinationPath "$env:LOCALAPPDATA\Programs\Seed"
$env:PATH = "$env:LOCALAPPDATA\Programs\Seed\bin;$env:PATH"
seed --version
```

The archive contains the compiler; **no C compiler is required**.

## Hello world

```sd
fn main() {
  print("hello, world");
}
```

```powershell
seed .\hello.sd -o .\hello.exe
.\hello.exe
```

Without `-o`, the wrapper writes the binary next to the source, so
`seed .\examples\01_hello.sd` writes `examples\01_hello.exe`.

## Build from source

```powershell
winget install --id BrechtSanders.WinLibs.POSIX.UCRT --exact
# put the mingw64\bin directory reported by winget on PATH
gcc --version
pwsh -NoProfile -File .\tools\seed_install.ps1 .\prefix
$env:PATH = "$PWD\prefix\bin;$env:PATH"
seed --version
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

`seed build` writes `build\<name>.exe`. A project has `seed.toml`, `seed.lock`,
`src/main.sd` and `tests/smoke.sd`.

## Libraries

A single file can import a sibling checkout:

```sd
import "../seed-libs/text/src/text.sd";
```

A project keeps imports inside the project. Vendor the package under
`src/deps`:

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

Then `seed pkg resolve`, `seed pkg install` and `seed build`.

## Troubleshooting

- **Execution-policy error in PowerShell 5.1**: use `seed.cmd`, not bare
  `seed`. The supported shell is PowerShell 7.
- **`seedc: line 1: expected 'fn'`**: save the file as UTF-8 **without BOM**.
- **`gcc` not found when building from source**: run `where.exe gcc` and add
  the winget package's `mingw64\bin` to `PATH`.
- **Machine-wide install refused**: the setup needs a trusted Authenticode
  signature; see [code signing](/signing/). A per-user install is allowed.
- **`hello.exe` not found**: use `-o .\hello.exe` or run the file next to the
  source (`examples\01_hello.exe`).
