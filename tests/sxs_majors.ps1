#!/usr/bin/env pwsh
# sxs_majors.ps1 - Windows side-by-side gate for two majors in one directory.
#
# libmath-1.dll and libmath-2.dll are distinct assemblies (identity
# Seed.libmath-MAJOR.dll). Two applications, each pinned to one major, sit in
# the same folder and both must start and use their own library.

[CmdletBinding()]
param(
    [string]$Seedc = '',
    [string]$Work = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$Root = Split-Path -Parent $PSScriptRoot
if (-not $IsWindows) {
    Write-Host 'sxs-majors: skipped (requires Windows)'
    exit 0
}
if ([string]::IsNullOrWhiteSpace($Seedc)) { $Seedc = Join-Path $Root '.build/seedc.exe' }
if (-not (Test-Path -LiteralPath $Seedc -PathType Leaf)) {
    [Console]::Error.WriteLine("sxs-majors: seedc not found: $Seedc")
    exit 1
}

$cleanup = $false
if ([string]::IsNullOrWhiteSpace($Work)) {
    $Work = Join-Path ([System.IO.Path]::GetTempPath()) ("seed-sxs-" + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $Work | Out-Null
    $cleanup = $true
}

function Fail([string]$message) {
    [Console]::Error.WriteLine("sxs-majors: FAIL - $message")
    exit 1
}

function New-AssemblyManifest([string]$path, [string]$assembly, [string]$version, [string]$file) {
    $xml = @"
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<assembly xmlns="urn:schemas-microsoft-com:asm.v1" manifestVersion="1.0">
  <assemblyIdentity type="win32" name="$assembly" version="$version" processorArchitecture="amd64"/>
  <file name="$file"/>
</assembly>
"@
    [System.IO.File]::WriteAllText($path, $xml)
}

try {
    Set-Content -LiteralPath (Join-Path $Work 'math1.sd') -Value @'
pub fn seed_add(a: int, b: int) -> int { return a + b; }
'@
    Set-Content -LiteralPath (Join-Path $Work 'math2.sd') -Value @'
pub fn seed_add(a: int, b: int) -> int { return a + b + 100; }
'@
    Set-Content -LiteralPath (Join-Path $Work 'app1.sd') -Value @'
extern fn seed_add(a: int, b: int) -> int from "libmath-1.dll";
fn main() { unsafe { print(seed_add(2, 3)); } }
'@
    Set-Content -LiteralPath (Join-Path $Work 'app2.sd') -Value @'
extern fn seed_add(a: int, b: int) -> int from "libmath-2.dll";
fn main() { unsafe { print(seed_add(2, 3)); } }
'@
    Push-Location $Work
    try {
        & $Seedc 'math1.sd' 'libmath-1.dll' windows lib=math@1.2.3
        if ($LASTEXITCODE -ne 0) { Fail 'libmath-1.dll did not build' }
        & $Seedc 'math2.sd' 'libmath-2.dll' windows lib=math@2.0.0
        if ($LASTEXITCODE -ne 0) { Fail 'libmath-2.dll did not build' }
        & $Seedc 'app1.sd' 'AppOne.exe' windows
        if ($LASTEXITCODE -ne 0) { Fail 'AppOne.exe did not build' }
        & $Seedc 'app2.sd' 'AppTwo.exe' windows
        if ($LASTEXITCODE -ne 0) { Fail 'AppTwo.exe did not build' }
    }
    finally {
        Pop-Location
    }

    $side = Join-Path $Work 'side'
    New-Item -ItemType Directory -Path $side | Out-Null
    foreach ($name in @('AppOne.exe', 'AppTwo.exe', 'libmath-1.dll', 'libmath-2.dll')) {
        Copy-Item -LiteralPath (Join-Path $Work $name) -Destination (Join-Path $side $name)
    }
    New-AssemblyManifest (Join-Path $side 'Seed.libmath-1.dll.manifest') 'Seed.libmath-1.dll' '1.0.0.0' 'libmath-1.dll'
    New-AssemblyManifest (Join-Path $side 'Seed.libmath-2.dll.manifest') 'Seed.libmath-2.dll' '2.0.0.0' 'libmath-2.dll'

    $one = & (Join-Path $side 'AppOne.exe')
    if ($LASTEXITCODE -ne 0) { Fail "AppOne failed (exit $LASTEXITCODE)" }
    if (($one -join "`n") -ne '5') { Fail "AppOne output: [$($one -join ',')]" }
    $two = & (Join-Path $side 'AppTwo.exe')
    if ($LASTEXITCODE -ne 0) { Fail "AppTwo failed (exit $LASTEXITCODE)" }
    if (($two -join "`n") -ne '105') { Fail "AppTwo output: [$($two -join ',')]" }

    # The two assemblies coexist; the app manifests name distinct identities.
    $app2 = [System.IO.File]::ReadAllBytes((Join-Path $side 'AppTwo.exe'))
    $app2Text = [System.Text.Encoding]::UTF8.GetString($app2)
    if ($app2Text -notmatch 'name="Seed\.libmath-2\.dll"') { Fail 'AppTwo has no libmath-2 dependency' }
    if ($app2Text -match 'name="Seed\.libmath-1\.dll"') { Fail 'AppTwo also depends on libmath-1' }
}
finally {
    if ($cleanup) { Remove-Item -LiteralPath $Work -Recurse -Force -ErrorAction SilentlyContinue }
}

Write-Host 'sxs-majors: ok'
exit 0
