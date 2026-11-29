# Windows validation with PowerShell

These runners use PowerShell/.NET process APIs and do not require Git Bash or
GNU utilities. Run them from the `seed-lang` repository root in PowerShell 7 or
Windows Terminal with a PowerShell 7 tab.

## Continue the work in Codex CLI

Open Windows Terminal or PowerShell 7, change to the repository, and start
Codex CLI there:

```powershell
Set-Location C:\dev\seed\seed-lang
codex
```

In the CLI session, review the current checkout and run the validation gates:

```text
/status
/permissions
```

`/permissions` is a Codex CLI command; it is not available in ChatGPT Desktop.
Use it to inspect or change the CLI session's approval and sandbox mode. Choose
the least access needed for the work. If the CLI was launched with a read-only
or restricted mode, restart it with an appropriate workspace-write or broader
mode according to the CLI's available options and your local policy. Do not
assume a setting in the Desktop session carries over to the CLI.

From the repository root, run:

```powershell
.\bootstrap\tests\run_diff.ps1
.\tests\windows_corpus.ps1 -CheckInstructions
```

The first command should finish with `seed0 differential: fails=0`. The second
should report all 98 corpus cases (89 expected to run successfully and 9
expected refusals) with no skips or breaks. If it reports four skipped cases,
the CLI's execution environment still cannot create the temporary `subst`
drive; inspect `/permissions` and the environment policy, or run that command
in a normal Windows Terminal PowerShell 7 window. Do not treat a skipped run as
a complete Windows corpus pass.

## Stage-0 differential gate

```powershell
.\bootstrap\tests\run_diff.ps1
```

This runs the positive and runtime programs, negative checker cases, all 88
compiler examples against the recorded exit/error/SHA goldens, and a second
compile to check determinism. The Windows PE corpus also includes ten directed
platform fixtures, including arena growth beyond the 64 MiB PE arena and a
locked-file `ReadFile` failure. The
complete run was verified here with
`seed0 differential: fails=0`.

Use `-SkipCorpus` for the faster positive/runtime/negative subset, or pass
`-Seed0 C:\path\to\seed0.exe` to select another interpreter build. `-KeepTemp`
retains intermediate output files for diagnosis.

## Windows PE corpus

```powershell
.\tests\windows_corpus.ps1 -CheckInstructions
```

The runner compiles each example for Windows, runs the PE in an isolated
directory, compares stdout as UTF-8 bytes and status against the golden, checks
the PE header/import/base-relocation fields, and optionally disassembles `.text`
with `objdump` to reject an emitted `syscall` instruction. Decoding instructions
avoids treating `0F 05` bytes inside an address displacement or data as code.
It reports `ok`, expected `refused`, stage-0 `gaps`, real `breaks`, and cases
skipped when the drive-root `tmp` directory is absent.

The runner tries to map a free drive letter to its scratch directory with
`subst`. This makes Unix-style absolute paths such as `/tmp/x` resolve inside
the test scratch. It also creates the empty `\dev\null` fixture used by one
example. The mapping and all files are removed after the run.

If `subst` is blocked by the session, the runner still compiles every case and
checks all PE headers, but marks the four absolute-path cases as `skipped` and
returns nonzero. Some restricted sessions return `Access denied` from
`subst.exe`; run the same command in an unrestricted Windows Terminal
PowerShell 7 session to exercise those four cases. Other useful options are `-Seed0`,
`-CompileTimeoutSeconds`, `-CaseTimeoutSeconds`, `-NoIsolatedDriveRoot`, and
`-KeepTemp`.

## Current result and follow-up

On the current checkout, `run_diff.ps1` passes with `fails=0`. The Windows
corpus passes with **98 cases: 89 ok, 9 expected refusals, 0 gaps, 0 breaks,
and 0 skips**, including all four drive-root cases, the 70 MB arena-growth
fixture, and the locked-file `ReadFile` failure.

PowerShell 7 is required because the scripts use .NET's `ProcessStartInfo`
`ArgumentList`, asynchronous stream capture, and process-tree termination.
