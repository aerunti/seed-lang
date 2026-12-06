#!/usr/bin/env pwsh
# Installed `seed` dispatcher. Generated layout:
#   bin/seed.ps1   this file
#   bin/seed.cmd   cmd.exe launcher
#   lib/seed/      seedc.exe, seed_project.ps1, seed_units.ps1, VERSION

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$self = $MyInvocation.MyCommand.Path
$libdir = Join-Path (Split-Path -Parent $self) '../lib/seed'
$compiler = Join-Path $libdir 'seedc.exe'
$helper = Join-Path $libdir 'seed_project.ps1'
$units = Join-Path $libdir 'seed_units.ps1'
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
$env:SEED_UNITS_PS1 = $units

$version = if (Test-Path -LiteralPath $versionFile -PathType Leaf) {
    (Get-Content -LiteralPath $versionFile -Raw).Trim()
} else {
    'unknown'
}

$argv = @($args)
if ($argv.Count -eq 0) {
    [Console]::Error.WriteLine('usage: seed <command> ... | seed FILE.sd [-o OUT]')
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
}

$source = $null
$output = $null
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
            [Console]::Error.WriteLine('usage: seed FILE.sd [-o OUT]')
            exit 0
        }
        '^-' {
            [Console]::Error.WriteLine("seed: unknown option $argument")
            exit 2
        }
        default {
            if ($null -eq $source) {
                $source = $argument
            } else {
                [Console]::Error.WriteLine('seed: more than one input')
                exit 2
            }
            $index++
        }
    }
}
if ($null -eq $source) {
    [Console]::Error.WriteLine('usage: seed FILE.sd [-o OUT]')
    exit 2
}
if ($null -eq $output) {
    $output = if ($IsWindows) {
        [System.IO.Path]::ChangeExtension($source, '.exe')
    } else {
        $source -replace '\.sd$', ''
    }
}

$compileArguments = @($source, $output)
if ($IsWindows) { $compileArguments += 'windows' }
& $compiler @compileArguments
$status = $LASTEXITCODE
if ($status -eq 0 -and -not $IsWindows) {
    & chmod 755 $output 2>$null
}
exit $status
