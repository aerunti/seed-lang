#!/usr/bin/env pwsh
# pack.ps1 - Windows distribution gate.
#
# Builds a toy app + Seed DLL, runs `seed pack` to produce the portable ZIP and
# the Inno Setup installer, installs it silently for the current user, checks
# the Programs and Features entry and the installed program, then uninstalls it
# and checks that the files and the entry are gone.
#
# Skips (exit 0) when Inno Setup is not installed; the installer path is opt-in
# tooling, not a compiler requirement.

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
    Write-Host 'pack: skipped (requires Windows)'
    exit 0
}
if ([string]::IsNullOrWhiteSpace($Seedc)) { $Seedc = Join-Path $Root '.build/seedc.exe' }
if (-not (Test-Path -LiteralPath $Seedc -PathType Leaf)) {
    [Console]::Error.WriteLine("pack: seedc not found: $Seedc")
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
    Write-Host 'pack: skipped (Inno Setup not installed)'
    exit 0
}

$cleanup = $false
if ([string]::IsNullOrWhiteSpace($Work)) {
    $Work = Join-Path ([System.IO.Path]::GetTempPath()) ("seed-pack-" + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $Work | Out-Null
    $cleanup = $true
}

function Fail([string]$message) {
    [Console]::Error.WriteLine("pack: FAIL - $message")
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

fn main() {
  unsafe {
    print(seed_add(2, 3));
    print(seed_mul(4, 5));
  }
}
'@
    Push-Location $Work
    try {
        & $Seedc 'libmath.sd' 'libmath-1.dll' windows lib=math@1.2.3
        if ($LASTEXITCODE -ne 0) { Fail 'the DLL did not build' }
        $iconBytes = [Convert]::FromBase64String('AAABAAEAEBAAAAEAIACzAAAAFgAAAIlQTkcNChoKAAAADUlIRFIAAAAQAAAAEAgGAAAAH/P/YQAAAAFzUkdCAK7OHOkAAAAEZ0FNQQAAsY8L/GEFAAAACXBIWXMAAA7DAAAOwwHHb6hkAAAASElEQVQ4T2NgiLL5TxHGECAVYwiQijEEomz+4wPoajEMIAbgNIAUMAgNIBVgGECqIYPUAGINQdGDbgAhQ9DVYjWAJIwhQCIGAIrRnWEjGS13AAAAAElFTkSuQmCC')
        [System.IO.File]::WriteAllBytes((Join-Path $Work 'app.ico'), $iconBytes)
        & $Seedc 'app.sd' 'app.exe' windows "icon=$(Join-Path $Work 'app.ico')"
        if ($LASTEXITCODE -ne 0) { Fail 'the app did not build' }
    }
    finally {
        Pop-Location
    }

    $dist = Join-Path $Work 'dist'
    $signCert = New-SelfSignedCertificate -Type CodeSigningCert `
        -Subject 'CN=Seed Pack Test' -CertStoreLocation 'Cert:\CurrentUser\My'
    $PackExe = Join-Path $Root '.build/seed_pack.exe'
    if (-not (Test-Path -LiteralPath $PackExe -PathType Leaf)) {
        & $Seedc (Join-Path $Root 'tools/seed/seed_pack.sd') $PackExe windows
        if ($LASTEXITCODE -ne 0) { Fail 'seed pack tool build failed' }
    }
    & $PackExe --exe (Join-Path $Work 'app.exe') `
        --libs (Join-Path $Work 'libmath-1.dll') --name 'SeedPackDemo' --version '1.0.0' `
        --publisher 'Seed' --out $dist --installer --iscc $Iscc --seedc $Seedc `
        --icon (Join-Path $Work 'app.ico') `
        --sign --cert-thumbprint $signCert.Thumbprint
    if ($LASTEXITCODE -ne 0) { Fail 'seed pack failed' }

    $setup = Join-Path $dist 'SeedPackDemo-1.0.0-setup.exe'
    $zip = Join-Path $dist 'SeedPackDemo-1.0.0-x86_64-windows.zip'
    $manifest = Join-Path $dist 'SeedPackDemo-1.0.0-x86_64-windows/manifest.json'
    $iss = Join-Path $dist 'SeedPackDemo.iss'
    foreach ($p in @($setup, $zip, $manifest, $iss)) {
        if (-not (Test-Path -LiteralPath $p -PathType Leaf)) { Fail "missing output: $p" }
    }

    $doc = Get-Content -LiteralPath $manifest -Raw | ConvertFrom-Json
    if ($doc.name -ne 'SeedPackDemo' -or $doc.version -ne '1.0.0' -or $doc.target -ne 'x86_64-windows') {
        Fail 'manifest identity is wrong'
    }
    foreach ($entry in $doc.files.PSObject.Properties) {
        $path = Join-Path (Split-Path -Parent $manifest) $entry.Name
        $hash = (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($entry.Value -ne "sha256:$hash") { Fail "manifest hash mismatch for $($entry.Name)" }
    }
    if ($doc.libraries.Count -ne 1) { Fail 'the manifest does not record the shipped library' }
    if ($doc.libraries[0].name -ne 'libmath-1.dll') { Fail "manifest library name: [$($doc.libraries[0].name)]" }
    if ($doc.libraries[0].version -ne '1.2') { Fail "manifest library version: [$($doc.libraries[0].version)]" }
    $packVi = (Get-Item -LiteralPath (Join-Path $Work 'libmath-1.dll')).VersionInfo
    if ($packVi.FileVersion -ne '1.2.3') { Fail "packaged DLL FileVersion: [$($packVi.FileVersion)]" }
    $appBytes = [System.IO.File]::ReadAllBytes((Join-Path $Work 'app.exe'))
    $appText = [System.Text.Encoding]::UTF8.GetString($appBytes)
    if ($appText -notmatch 'name="Seed\.libmath-1\.dll"') { Fail 'the executable manifest has no library dependency' }
    $asmManifest = Join-Path $dist 'SeedPackDemo-1.0.0-x86_64-windows/Seed.libmath-1.dll.manifest'
    if (-not (Test-Path -LiteralPath $asmManifest -PathType Leaf)) { Fail 'seed pack did not write the assembly manifest' }
    $asmText = Get-Content -LiteralPath $asmManifest -Raw
    if ($asmText -notmatch 'name="Seed\.libmath-1\.dll"') { Fail 'the assembly manifest identity is wrong' }
    if ($asmText -notmatch '<file name="libmath-1\.dll"/>') { Fail 'the assembly manifest does not list the DLL' }

    $signedExe = Join-Path $dist 'SeedPackDemo-1.0.0-x86_64-windows/SeedPackDemo.exe'
    $signedDll = Join-Path $dist 'SeedPackDemo-1.0.0-x86_64-windows/libmath-1.dll'
    foreach ($signed in @($signedExe, $signedDll, $setup)) {
        $sig = Get-AuthenticodeSignature -LiteralPath $signed
        if ($null -eq $sig.SignerCertificate -or
            $sig.SignerCertificate.Thumbprint -ne $signCert.Thumbprint) {
            Fail "missing or wrong signature: $signed"
        }
    }
    $tampered = Join-Path $Work 'tampered.exe'
    $tamperedBytes = [System.IO.File]::ReadAllBytes($signedExe)
    $tamperedBytes[0x210] = $tamperedBytes[0x210] -bxor 0xFF
    [System.IO.File]::WriteAllBytes($tampered, $tamperedBytes)
    if ((Get-AuthenticodeSignature -LiteralPath $tampered).Status -ne 'HashMismatch') {
        Fail 'a tampered executable still verifies'
    }
    Remove-Item -LiteralPath "Cert:\CurrentUser\My\$($signCert.Thumbprint)" -Force -ErrorAction SilentlyContinue

    # Shipping a library the app does not import is an ABI error.
    Set-Content -LiteralPath (Join-Path $Work 'libother.sd') -Value @'
pub fn seed_add(a: int, b: int) -> int { return a + b; }
'@
    & $Seedc (Join-Path $Work 'libother.sd') (Join-Path $Work 'libother.dll') windows
    if ($LASTEXITCODE -ne 0) { Fail 'the unrelated DLL did not build' }
    & $PackExe --exe (Join-Path $Work 'app.exe') `
        --libs (Join-Path $Work 'libother.dll') --name 'SeedPackWrong' --version '1.0.0' `
        --out (Join-Path $Work 'dist-wrong') --seedc $Seedc *> $null
    if ($LASTEXITCODE -eq 0) { Fail 'seed pack accepted an unrelated library' }

    # A kind = "lib" project publishes a major-versioned DLL name.
    $proj = Join-Path $Work 'libproj'
    [void][System.IO.Directory]::CreateDirectory((Join-Path $proj 'src'))
    Set-Content -LiteralPath (Join-Path $proj 'seed.toml') -Value @'
[package]
name = "winlib"
version = "2.3.4"
kind = "lib"

[dependencies]
'@
    Set-Content -LiteralPath (Join-Path $proj 'seed.lock') -Value '{"dependencies":{},"package":{"name":"winlib","version":"2.3.4"}}'
    Set-Content -LiteralPath (Join-Path $proj 'src/winlib.sd') -Value @'
pub fn winlib_add(a: int, b: int) -> int { return a + b; }
'@
    $env:SEEDC_BIN = $Seedc
    $env:SEED_ROOT = $Root
    $env:SEED_PROJECT_CACHE = Join-Path $Work 'projcache'
    $projTool = Join-Path $Root '.build/seed_project.exe'
    if (-not (Test-Path -LiteralPath $projTool -PathType Leaf)) {
        & $Seedc (Join-Path $Root 'tools/seed/seed_project.sd') $projTool windows
        if ($LASTEXITCODE -ne 0) { Fail 'seed_project build failed' }
    }
    & $projTool build $proj *> $null
    if ($LASTEXITCODE -ne 0) { Fail 'the kind=lib project did not build' }
    $libOut = Join-Path $proj 'build/libwinlib-2.dll'
    if (-not (Test-Path -LiteralPath $libOut -PathType Leaf)) { Fail 'the project did not publish libwinlib-2.dll' }
    $libInfo = Join-Path $Work 'winlib.info'
    & $Seedc '--lib-info' $libOut $libInfo
    if ($LASTEXITCODE -ne 0) { Fail 'lib-info failed on the project DLL' }
    $infoText = Get-Content -LiteralPath $libInfo -Raw
    if ($infoText -notmatch 'name=libwinlib-2\.dll') { Fail "project DLL identity: [$infoText]" }
    if ($infoText -notmatch 'version=2\.3') { Fail "project DLL version: [$infoText]" }
    $projVi = (Get-Item -LiteralPath $libOut).VersionInfo
    if ($projVi.FileVersion -ne '2.3.4') { Fail "project DLL FileVersion: [$($projVi.FileVersion)]" }
    if ($projVi.ProductName -ne 'libwinlib-2.dll') { Fail "project DLL ProductName: [$($projVi.ProductName)]" }

    $script = Get-Content -LiteralPath $iss -Raw
    foreach ($needle in @('DefaultDirName={autopf}\SeedPackDemo',
                          'PrivilegesRequiredOverridesAllowed=dialog commandline',
                          'CreateUninstallRegKey=yes',
                          'UninstallDisplayIcon={app}\SeedPackDemo.exe')) {
        if (-not $script.Contains($needle)) { Fail "the Inno script lacks: $needle" }
    }
    if (-not $script.Contains('SetupIconFile=')) { Fail 'the Inno script has no SetupIconFile' }

    $installDir = Join-Path $Work 'installed'
    $install = Start-Process -FilePath $setup -Wait -PassThru -ArgumentList @(
        '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/CURRENTUSER', "/DIR=$installDir")
    if ($install.ExitCode -ne 0) { Fail "the installer failed (exit $($install.ExitCode))" }
    $app = Join-Path $installDir 'SeedPackDemo.exe'
    if (-not (Test-Path -LiteralPath $app -PathType Leaf)) { Fail 'the installer did not place the app' }
    if (-not (Test-Path -LiteralPath (Join-Path $installDir 'libmath-1.dll') -PathType Leaf)) {
        Fail 'the installer did not place the DLL'
    }
    if (-not (Test-Path -LiteralPath (Join-Path $installDir 'Seed.libmath-1.dll.manifest') -PathType Leaf)) {
        Fail 'the installer did not place the assembly manifest'
    }

    $output = & $app
    if ($LASTEXITCODE -ne 0) { Fail "the installed app failed (exit $LASTEXITCODE)" }
    if (($output -join "`n") -ne "5`n20") { Fail "unexpected output: [$($output -join ',')]" }
    Add-Type -AssemblyName System.Drawing
    if ($null -eq [System.Drawing.Icon]::ExtractAssociatedIcon($app)) {
        Fail 'the installed app has no embedded icon'
    }
    if ($null -eq [System.Drawing.Icon]::ExtractAssociatedIcon($setup)) {
        Fail 'the installer has no icon'
    }

    $entry = Get-ChildItem 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall' |
        Where-Object { (Get-ItemProperty $_.PSPath).DisplayName -eq 'SeedPackDemo' } |
        Select-Object -First 1
    if ($null -eq $entry) { Fail 'no Programs and Features entry for the per-user install' }
    $props = Get-ItemProperty $entry.PSPath
    if ([string]::IsNullOrWhiteSpace($props.UninstallString)) { Fail 'the uninstall entry has no command' }
    if ($props.DisplayVersion -ne '1.0.0') { Fail 'the uninstall entry has the wrong version' }

    $uninstaller = Join-Path $installDir 'unins000.exe'
    if (-not (Test-Path -LiteralPath $uninstaller -PathType Leaf)) { Fail 'the uninstaller is missing' }
    $uninstall = Start-Process -FilePath $uninstaller -Wait -PassThru -ArgumentList @(
        '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART')
    if ($uninstall.ExitCode -ne 0) { Fail "the uninstaller failed (exit $($uninstall.ExitCode))" }
    Start-Sleep -Milliseconds 300
    if (Test-Path -LiteralPath $installDir) {
        $left = @(Get-ChildItem -LiteralPath $installDir -ErrorAction SilentlyContinue)
        if ($left.Count -gt 0) { Fail 'the uninstaller left files behind' }
    }
    $entry = Get-ChildItem 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall' |
        Where-Object { (Get-ItemProperty $_.PSPath).DisplayName -eq 'SeedPackDemo' } |
        Select-Object -First 1
    if ($null -ne $entry) { Fail 'the uninstaller left the Programs and Features entry' }
}
finally {
    if ($cleanup) { Remove-Item -LiteralPath $Work -Recurse -Force -ErrorAction SilentlyContinue }
}

Write-Host 'pack: ok'
exit 0
