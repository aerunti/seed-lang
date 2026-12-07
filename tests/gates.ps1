#!/usr/bin/env pwsh
# gates.ps1 -- Windows/PowerShell gate runner for seed-lang.
#
#   pwsh -NoProfile -File tests/gates.ps1 [-SkipDiff] [-SkipCorpus]
#       [-SkipHttpSignal] [-NoInstructions] [-Seed0 PATH] [-Cache DIR]
#
# This is the supported Windows validation path. It uses PowerShell 7 and
# native tools only; Linux and macOS keep using `make gates-*` and the shell
# scripts. The full Linux behavior matrix is not claimed on Windows.

[CmdletBinding()]
param(
    [string]$Seed0 = '',
    [string]$Cache = '',
    [switch]$SkipDiff,
    [switch]$SkipCorpus,
    [switch]$SkipHttpSignal,
    [switch]$NoInstructions,
    [switch]$SkipInstaller,
    [switch]$NoMachineElevate
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if ($PSVersionTable.PSVersion.Major -lt 7) {
    [Console]::Error.WriteLine('gates: PowerShell 7 or newer is required')
    exit 1
}

$Root = Split-Path -Parent $PSScriptRoot
$failures = [System.Collections.Generic.List[string]]::new()

function Invoke-Gate {
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][scriptblock]$Action
    )

    Write-Host "gates: $Name"
    try {
        & $Action
        if ($LASTEXITCODE -ne 0) {
            $failures.Add("$Name (exit $LASTEXITCODE)")
        }
    } catch {
        $failures.Add("$Name ($($_.Exception.Message))")
    }
}

if ([string]::IsNullOrWhiteSpace($Seed0)) {
    $seedbuild = Join-Path $Root 'bootstrap/seed0.exe'
    $seedc = Join-Path $Root '.build/seedc.exe'
    $buildArguments = @((Join-Path $Root 'tools/seed/seedbuild.sd'), '--', 'build', (Join-Path $Root 'compiler/seedc.sd'), '--out', $seedc)
    if ($Cache) { $buildArguments += @('--cache', $Cache) }
    $env:SEED_ROOT = $Root
    $buildExit = 0
    & $seedbuild @buildArguments
    if ($null -ne $LASTEXITCODE) { $buildExit = $LASTEXITCODE }
    if ($buildExit -ne 0 -or -not (Test-Path -LiteralPath $seedc -PathType Leaf)) {
        [Console]::Error.WriteLine('gates: the compiler build failed')
        exit 1
    }
    $Seed0 = Join-Path $Root 'bootstrap/seed0.exe'
}
if (-not (Test-Path -LiteralPath $Seed0 -PathType Leaf)) {
    $gcc = Get-Command gcc.exe -ErrorAction SilentlyContinue
    if ($null -eq $gcc) {
        [Console]::Error.WriteLine('gates: seed0 not found and gcc is not on PATH; see docs/WINDOWS.md')
        exit 1
    }
    Write-Host 'gates: building the stage-0 interpreter'
    $bootstrap = Join-Path $Root 'bootstrap'
    $sources = @(Get-ChildItem -LiteralPath $bootstrap -Filter '*.c' -File |
        ForEach-Object { $_.FullName })
    & $gcc.Source '-std=c11' '-O2' '-Wall' '-Wextra' '-I' $bootstrap '-o' $Seed0 @sources
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $Seed0 -PathType Leaf)) {
        [Console]::Error.WriteLine('gates: the stage-0 build failed')
        exit 1
    }
}

Invoke-Gate -Name 'Windows import paths (backslash)' -Action {
    & (Join-Path $Root 'tests/windows_import_path.ps1') -Seedc (Join-Path $Root '.build/seedc.exe')
}

if (-not $SkipDiff) {
    Invoke-Gate -Name 'stage-0 differential' -Action {
        & (Join-Path $Root 'tests/bootstrap/run_diff.ps1') -Seed0 $Seed0
    }
}

if (-not $SkipCorpus) {
    Invoke-Gate -Name 'Windows PE corpus' -Action {
        $corpusExe = Join-Path $Root '.build/seed_windows_corpus.exe'
        if (-not (Test-Path -LiteralPath $corpusExe -PathType Leaf)) {
            & $Seed0 (Join-Path $Root 'compiler/seedc.sd') -- `
                (Join-Path $Root 'tools/seed/seed_windows_corpus.sd') $corpusExe windows
            if ($LASTEXITCODE -ne 0) { throw 'windows corpus tool build failed' }
        }
        $corpusArgs = @('--seed0', $Seed0)
        $hasObjdump = $null -ne (Get-Command objdump.exe -ErrorAction SilentlyContinue)
        if (-not $NoInstructions -and $hasObjdump) { $corpusArgs += '--check-instructions' }
        elseif (-not $NoInstructions) {
            Write-Host 'gates: objdump not found; corpus runs without -CheckInstructions'
        }
        $env:SEED_ROOT = $Root
        & $corpusExe @corpusArgs
    }
}

if (-not $SkipHttpSignal) {
    Invoke-Gate -Name 'HTTP signal integration' -Action {
        & (Join-Path $Root 'tests/windows_http_signal_integration.ps1')
    }
    Invoke-Gate -Name 'HTTP adoption (containers + alias)' -Action {
        & (Join-Path $Root 'tests/http_adoption.ps1') -Seedc (Join-Path $Root '.build/seedc.exe')
    }
}

Invoke-Gate -Name 'shared library (PE DLL)' -Action {
    & (Join-Path $Root 'tests/shared_lib.ps1') -Seedc (Join-Path $Root '.build/seedc.exe')
}

Invoke-Gate -Name 'Windows sxs majors' -Action {
    & (Join-Path $Root 'tests/sxs_majors.ps1') -Seedc (Join-Path $Root '.build/seedc.exe')
}

if (-not $SkipInstaller) {
    Invoke-Gate -Name 'Windows packaging (install/uninstall)' -Action {
        & (Join-Path $Root 'tests/pack.ps1') -Seedc (Join-Path $Root '.build/seedc.exe')
    }

    Invoke-Gate -Name 'Windows release job' -Action {
        & (Join-Path $Root 'tests/release.ps1') -Seedc (Join-Path $Root '.build/seedc.exe')
    }

    Invoke-Gate -Name 'Windows installer preflight (machine)' -Action {
        & (Join-Path $Root 'tests/machine.ps1') -Seedc (Join-Path $Root '.build/seedc.exe') -NoElevate:$NoMachineElevate
    }
}

if ($failures.Count -gt 0) {
    Write-Host "gates: failed ($($failures.Count))"
    foreach ($failure in $failures) { Write-Host "  $failure" }
    exit 1
}
Write-Host 'gates: ok'
exit 0
