#!/usr/bin/env pwsh
# seed_install.ps1 -- install the Seed toolchain on Windows/PowerShell.
#
#   pwsh -NoProfile -File tools/seed_install.ps1 DIR [--cache DIR]
#
# Layout under DIR:
#   DIR/lib/seed/          compiler and PowerShell helpers
#   DIR/bin/seed.ps1       unified command wrapper plus legacy FILE.sd mode
#   DIR/bin/seed.cmd       cmd.exe launcher for seed.ps1
#
# This is the Windows twin of tools/seed_install.sh. It does not invoke Bash,
# Git Bash or MSYS2.

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$Root = Split-Path -Parent $PSScriptRoot
$Destination = $null
$Cache = $null
$argv = @($args)
$index = 0
while ($index -lt $argv.Count) {
    switch ($argv[$index]) {
        '--cache' {
            if ($index + 1 -ge $argv.Count) {
                [Console]::Error.WriteLine('seed_install: --cache needs a directory')
                exit 2
            }
            $Cache = $argv[$index + 1]
            $index += 2
        }
        default {
            if ($null -eq $Destination) {
                $Destination = $argv[$index]
                $index++
            } else {
                [Console]::Error.WriteLine("seed_install: unknown argument $($argv[$index])")
                exit 2
            }
        }
    }
}
if ([string]::IsNullOrWhiteSpace($Destination)) {
    [Console]::Error.WriteLine('usage: seed_install.ps1 DIR [--cache DIR]')
    exit 2
}

$Destination = [System.IO.Path]::GetFullPath($Destination)
$binDir = Join-Path $Destination 'bin'
$libDir = Join-Path $Destination 'lib/seed'
[void][System.IO.Directory]::CreateDirectory($binDir)
[void][System.IO.Directory]::CreateDirectory($libDir)

$seedbuild = Join-Path $PSScriptRoot 'seedbuild.ps1'
$seedc = Join-Path $libDir 'seedc.exe'
$buildArguments = @('build', (Join-Path $Root 'compiler/seedc.sd'), '--out', $seedc)
if ($Cache) { $buildArguments += @('--cache', $Cache) }
$buildExit = 0
& $seedbuild @buildArguments
if ($null -ne $LASTEXITCODE) { $buildExit = $LASTEXITCODE }
if ($buildExit -ne 0) {
    [Console]::Error.WriteLine('seed_install: the compiler build failed')
    exit 1
}
if (-not (Test-Path -LiteralPath $seedc -PathType Leaf)) {
    [Console]::Error.WriteLine('seed_install: the compiler build produced no seedc.exe')
    exit 1
}

Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'seed_project.ps1') -Destination (Join-Path $libDir 'seed_project.ps1') -Force
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'seed_run.ps1') -Destination (Join-Path $libDir 'seed_run.ps1') -Force
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'seed/seed_units.sd') -Destination (Join-Path $libDir 'seed_units.sd') -Force
$seed0 = Join-Path $Root 'bootstrap/seed0.exe'
if (-not (Test-Path -LiteralPath $seed0 -PathType Leaf)) {
    [Console]::Error.WriteLine('seed_install: the stage-0 interpreter was not built')
    exit 1
}
Copy-Item -LiteralPath $seed0 -Destination (Join-Path $libDir 'seed0.exe') -Force
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'seed_doc.sd') -Destination (Join-Path $libDir 'seed_doc.sd') -Force
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'seed_doc_markdown.sd') -Destination (Join-Path $libDir 'seed_doc_markdown.sd') -Force
Copy-Item -LiteralPath (Join-Path $Root 'VERSION') -Destination (Join-Path $libDir 'VERSION') -Force

Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'seed_wrapper.ps1') -Destination (Join-Path $binDir 'seed.ps1') -Force
$launcherPath = Join-Path $binDir 'seed.cmd'
$launcher = [System.IO.File]::ReadAllText((Join-Path $PSScriptRoot 'seed_launcher.cmd'))
[System.IO.File]::WriteAllText($launcherPath, ($launcher -replace "`r?`n", "`r`n"))
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'sdrun.cmd') -Destination (Join-Path $binDir 'sdrun.cmd') -Force

Write-Host "seed_install: installed into $Destination (bin/seed.cmd, lib/seed/seedc.exe)"
