#!/usr/bin/env pwsh
# Installed `seed` dispatcher. Generated layout:
#   bin/seed.ps1   this file
#   bin/seed.cmd   cmd.exe launcher
#   lib/seed/      seedc.exe, seed0.exe, seed_project.ps1, seed_units.sd, VERSION

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Windows PowerShell 5.1 has no $IsWindows; PowerShell 7 sets it. Define the
# same switch so one script runs under both.
if (-not (Test-Path variable:IsWindows)) {
    $IsWindows = ($env:OS -eq 'Windows_NT') -or
        ([System.Environment]::OSVersion.Platform -eq 'Win32NT')
}

$self = $MyInvocation.MyCommand.Path
$libdir = Join-Path (Split-Path -Parent $self) '../lib/seed'
$compiler = Join-Path $libdir 'seedc.exe'
$helper = Join-Path $libdir 'seed_project.ps1'
$units = Join-Path $libdir 'seed_units.sd'
$seed0 = Join-Path $libdir 'seed0.exe'
$versionFile = Join-Path $libdir 'VERSION'

if (-not (Test-Path -LiteralPath $compiler -PathType Leaf)) {
    [Console]::Error.WriteLine("seed: compiler not found at $compiler")
    exit 1
}
if (-not (Test-Path -LiteralPath $helper -PathType Leaf)) {
    [Console]::Error.WriteLine("seed: project tools not found at $helper")
    exit 1
}

$env:SEEDC_BIN = $compiler
$env:SEED_UNITS_SD = $units
$env:SEED0_BIN = $seed0

$version = if (Test-Path -LiteralPath $versionFile -PathType Leaf) {
    (Get-Content -LiteralPath $versionFile -Raw).Trim()
} else {
    'unknown'
}

$argv = @($args)
if ($argv.Count -eq 0) {
    [Console]::Error.WriteLine('usage: seed <command> ... | seed FILE.sd [-- args...] [-o OUT]')
    exit 2
}

switch ($argv[0]) {
    '--version' { Write-Output "seed $version"; exit 0 }
    '-V' { Write-Output "seed $version"; exit 0 }
    '--help' { & $helper '--help'; exit $LASTEXITCODE }
    '-h' { & $helper '--help'; exit $LASTEXITCODE }
    'help' { & $helper '--help'; exit $LASTEXITCODE }
    'new' { & $helper @argv; exit $LASTEXITCODE }
    'init' { & $helper @argv; exit $LASTEXITCODE }
    'check' { & $helper @argv; exit $LASTEXITCODE }
    'build' { & $helper @argv; exit $LASTEXITCODE }
    'run' { & $helper @argv; exit $LASTEXITCODE }
    'test' { & $helper @argv; exit $LASTEXITCODE }
    'doc' { & $helper @argv; exit $LASTEXITCODE }
    'pkg' { & $helper @argv; exit $LASTEXITCODE }
    'cache' { & $helper @argv; exit $LASTEXITCODE }
}

$source = $null
$output = $null
$scriptArgs = @()
$index = 0
while ($index -lt $argv.Count) {
    $argument = $argv[$index]
    switch -Regex ($argument) {
        '^-o$' {
            if ($index + 1 -ge $argv.Count) {
                [Console]::Error.WriteLine('seed: -o needs a path')
                exit 2
            }
            $output = $argv[$index + 1]
            $index += 2
            break
        }
        '^-o(.+)$' {
            $output = $Matches[1]
            $index++
            break
        }
        '^-(h|help)$' {
            [Console]::Error.WriteLine('usage: seed FILE.sd [-- args...] [-o OUT]')
            exit 0
        }
        '^-' {
            if ($null -eq $source) {
                [Console]::Error.WriteLine("seed: unknown option $argument")
                exit 2
            }
            $scriptArgs += $argument
            $index++
        }
        default {
            if ($null -eq $source) {
                $source = $argument
            } else {
                $scriptArgs += $argument
            }
            $index++
        }
    }
}
if ($null -eq $source) {
    [Console]::Error.WriteLine('usage: seed FILE.sd [-- args...] [-o OUT]')
    exit 2
}
if ($null -eq $output) {
    # No -o: run through the compiled-script cache instead of leaving a binary
    # next to the source. `-o` keeps the compile-only behavior.
    $runner = Join-Path $libdir 'seed_run.exe'
    if (-not (Test-Path -LiteralPath $runner -PathType Leaf)) {
        [Console]::Error.WriteLine("seed: runner not found at $runner")
        exit 1
    }
    $all = @($source) + $scriptArgs
    & $runner @all
    exit $LASTEXITCODE
}

$compileArguments = @($source, $output)
if ($IsWindows) { $compileArguments += 'windows' }
& $compiler @compileArguments
$status = $LASTEXITCODE
if ($status -eq 0 -and -not $IsWindows) {
    & chmod 755 $output 2>$null
}
exit $status
