#!/usr/bin/env pwsh
# release.ps1 - Windows release-job gate.
#
# Builds a toy app + versioned DLL, runs tools/release_windows.ps1 with a
# self-signed certificate (pack, sign, verify, install, run, uninstall) and
# checks release.json. Skips when Inno Setup is not installed.

[CmdletBinding()]
param(
    [string]$Seedc = '',
    [string]$Iscc = '',
    [string]$Work = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$Root = Split-Path -Parent $PSScriptRoot
if (-not $IsWindows) {
    Write-Host 'release: skipped (requires Windows)'
    exit 0
}
if ([string]::IsNullOrWhiteSpace($Seedc)) { $Seedc = Join-Path $Root '.build/seedc.exe' }
if (-not (Test-Path -LiteralPath $Seedc -PathType Leaf)) {
    [Console]::Error.WriteLine("release: seedc not found: $Seedc")
    exit 1
}
if ([string]::IsNullOrWhiteSpace($Iscc)) {
    foreach ($c in @((Join-Path $env:LOCALAPPDATA 'Programs/Inno Setup 6/ISCC.exe'),
                     'C:\Program Files (x86)\Inno Setup 6\ISCC.exe',
                     'C:\Program Files\Inno Setup 6\ISCC.exe')) {
        if (Test-Path -LiteralPath $c) { $Iscc = $c; break }
    }
}
if ([string]::IsNullOrWhiteSpace($Iscc) -or -not (Test-Path -LiteralPath $Iscc -PathType Leaf)) {
    Write-Host 'release: skipped (Inno Setup not installed)'
    exit 0
}

$cleanup = $false
if ([string]::IsNullOrWhiteSpace($Work)) {
    $Work = Join-Path ([System.IO.Path]::GetTempPath()) ("seed-release-gate-" + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $Work | Out-Null
    $cleanup = $true
}

function Fail([string]$message) {
    [Console]::Error.WriteLine("release: FAIL - $message")
    exit 1
}

try {
    Set-Content -LiteralPath (Join-Path $Work 'libmath.sd') -Value @'
pub fn seed_add(a: int, b: int) -> int { return a + b; }
pub fn seed_mul(a: int, b: int) -> int { return a * b; }
'@
    Set-Content -LiteralPath (Join-Path $Work 'app.sd') -Value @'
extern fn seed_add(a: int, b: int) -> int from "libmath-1.dll";
extern fn seed_mul(a: int, b: int) -> int from "libmath-1.dll";
fn main() { unsafe { print(seed_add(2, 3)); print(seed_mul(4, 5)); } }
'@
    Push-Location $Work
    try {
        & $Seedc 'libmath.sd' 'libmath-1.dll' windows lib=math@1.2.3
        if ($LASTEXITCODE -ne 0) { Fail 'the DLL did not build' }
        & $Seedc 'app.sd' 'app.exe' windows
        if ($LASTEXITCODE -ne 0) { Fail 'the app did not build' }
    }
    finally {
        Pop-Location
    }

    $out = Join-Path $Work 'release'
    $RelExe = Join-Path $Root '.build/seed_release_windows.exe'
    if (-not (Test-Path -LiteralPath $RelExe -PathType Leaf)) {
        & $Seedc (Join-Path $Root 'tools/seed/seed_release_windows.sd') $RelExe windows
        if ($LASTEXITCODE -ne 0) { Fail 'release tool build failed' }
    }
    $env:SEED_ROOT = $Root
    & $RelExe --exe (Join-Path $Work 'app.exe') --libs (Join-Path $Work 'libmath-1.dll') `
        --name 'ReleaseDemo' --version '1.0.0' --out $out --seedc $Seedc --iscc $Iscc `
        --self-signed --expected-output "5`n20"
    if ($LASTEXITCODE -ne 0) { Fail 'the release job failed' }

    $recordPath = Join-Path $out 'release.json'
    if (-not (Test-Path -LiteralPath $recordPath -PathType Leaf)) { Fail 'release.json was not written' }
    $record = Get-Content -LiteralPath $recordPath -Raw | ConvertFrom-Json
    if (-not $record.signed) { Fail 'release.json does not record a signature' }
    if (-not $record.installed) { Fail 'release.json does not record the install check' }
    if ($record.output -ne "5`n20") { Fail "release.json output: [$($record.output)]" }
    if ($record.artifacts.Count -lt 3) { Fail "release.json artifacts: $($record.artifacts.Count)" }
    foreach ($artifact in $record.artifacts) {
        if ($artifact.sha256 -notmatch '^[0-9a-f]{64}$') { Fail "bad artifact hash: $($artifact.file)" }
        if ($artifact.signer -ne $record.signer) { Fail "signer mismatch: $($artifact.file)" }
    }
    $setup = Join-Path $out 'ReleaseDemo-1.0.0-setup.exe'
    if (-not (Test-Path -LiteralPath $setup -PathType Leaf)) { Fail 'the setup artifact is missing' }
}
finally {
    if ($cleanup) { Remove-Item -LiteralPath $Work -Recurse -Force -ErrorAction SilentlyContinue }
}

Write-Host 'release: ok'
exit 0
