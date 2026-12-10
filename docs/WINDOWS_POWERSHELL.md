# Windows validation with PowerShell

The supported Windows path is **PowerShell 7**, not Git Bash. The runners use
PowerShell/.NET process APIs and native tools; they do not require Git Bash,
MSYS2, GNU make or the POSIX shell utilities. Linux and macOS keep using the
shell scripts and `make`.

Run the commands from the repository root in PowerShell 7 or Windows Terminal
with a PowerShell 7 tab.

## Requirements

- PowerShell 7 or newer. Windows PowerShell 5.1 is not supported because the
  runners use `ProcessStartInfo.ArgumentList`.
- MinGW-w64 GCC on `PATH`, or a prebuilt `bootstrap/seed0.exe`.
- Optional: `objdump` for `-CheckInstructions`, and `gcc` for the three C
  fixtures (`rebase_loader`, `ffi`, `net_udp`).
- Optional: the sibling `../seed-libs` checkout for the HTTP/DNS library cases.
  During the rename `../libs` is accepted as a fallback.

## Build and install

```powershell
.\bootstrap\seed0.exe .\tools\seed\seedbuild.sd -- build .\compiler\seedc.sd --out .\.build\seedc.exe
.\bootstrap\seed0.exe .\tools\seed\seed_install.sd -- .\prefix
$env:PATH = "$PWD\prefix\bin;$env:PATH"
seed --version
seed .\examples\01_hello.sd -o .\hello.exe
.\hello.exe
```

The installer builds `bootstrap/seed0.exe` when needed, builds `seedc.exe`
through `tools/seed/seedbuild.sd` (under `seed0.exe`), and installs `prefix\bin\seed.cmd` plus
`prefix\bin\seed.exe` (compiled `tools/seed/seed_wrapper.sd`). The launcher supports the project commands (`new`,
`init`, `check`, `build`, `run`, `test`, `pkg`) and the legacy single-file form.

To build the compiler without installing it:

```powershell
.\bootstrap\seed0.exe .\tools\seed\seedbuild.sd -- build .\compiler\seedc.sd `
  --out .\.build\seedc.exe --cache .\.build\seed-cache
```

## Gates

```powershell
.\.build\seed_gates.exe --check-instructions
```

`tests/gates/seed_gates.sd` (compiled `seed_gates.exe`) runs:

1. `tests/gates/seed_bootstrap_diff.sd` - the stage-0 differential gate.
2. `tests/gates/seed_windows_corpus.sd` (compiled `seed_windows_corpus.exe`) — the Windows PE corpus.
3. `tests/gates/seed_windows_http_signal.sd` (compiled `seed_windows_http_signal.exe`) - the HTTP signal fixture.

Useful options: `--skip-diff`, `--skip-corpus`, `--skip-http-signal`, `--no-instructions`,
`--seed0 PATH`, `--cache DIR`.

The stage-0 differential gate can also be run alone:

```powershell
.\.build\seed_bootstrap_diff.exe --seed0 .\bootstrap\seed0.exe
```

It reports `seed0 differential: fails=0` on success. `--skip-corpus` runs the
faster positive/runtime/negative subset; `--seed0` selects another interpreter;
`--keep-temp` retains intermediate files.

## Windows PE corpus

```powershell
.\.build\seed_windows_corpus.exe --check-instructions
```

The runner compiles each example for Windows, runs the PE in an isolated
directory, compares stdout as UTF-8 bytes and the exit status against the
golden, checks the PE header/import/base-relocation fields, and optionally
disassembles `.text` with `objdump` to reject an emitted `syscall` instruction.
It reports `ok`, expected `refused`, stage-0 `gaps`, real `breaks`, and cases
skipped when the drive-root `tmp` directory is absent.

The runner tries to map a free drive letter to its scratch directory with
`subst`. This makes Unix-style absolute paths such as `/tmp/x` resolve inside
the test scratch, and it creates the empty `\dev\null` fixture used by one
example. The mapping and all files are removed after the run.

If `subst` is blocked by the session, the runner still compiles every case and
checks all PE headers, but marks the four absolute-path cases as `skipped` and
returns nonzero. Run the command in an unrestricted Windows Terminal PowerShell
7 session to exercise those four cases. Other useful options are `-Seed0`,
`-CompileTimeoutSeconds`, `-CaseTimeoutSeconds`, `-NoIsolatedDriveRoot` and
`-KeepTemp`.

## Current result

The latest recorded Windows run is **cases=125, ok=124, refused=1, gaps=0,
breaks=0, skipped=0**, including all four drive-root cases, the 70 MB
arena-growth fixture and the locked-file `ReadFile` failure. The full details
are in [`WINDOWS_PORT.md`](WINDOWS_PORT.md).

## Library tests

From the sibling library checkout:

```powershell
cd ..\seed-libs
..\seed-lang\.build\seedc.exe run-tests-windows.sd run-tests-windows.exe windows
.\run-tests-windows.exe
```

`run-tests-windows.sd` is a Seed program compiled once with the native
compiler; it builds the portable package tests, runs each one and checks for
`ok`, then builds and checks `sortfield` and the net-hostname tool. The
Linux-only `io`, `sync`, `channel`, `task` and `mem` packages and the shell
integration suites are reported as skipped; pass `--include-linux-only` to try
them explicitly. `--package NAME,...` selects a subset and `--seedc PATH`
reuses an existing compiler.

## What is not PowerShell

The Linux/macOS behavior matrix (`make gates-*`, the integration suites, the
dependency store) remains a shell path. The Windows contract does not invoke
it. A Windows run is complete only when the Seed Windows corpus gate
(`tests/gates/seed_windows_corpus.sd`) and, when the library surface is in
scope, `seed-libs/run-tests-windows.sd` are green.
