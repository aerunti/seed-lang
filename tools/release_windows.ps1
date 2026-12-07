#!/usr/bin/env pwsh
# release_windows.ps1 -- the Windows release job.
#
#   pwsh -NoProfile -File tools/release_windows.ps1 `
#       -Exe build/app.exe -Libs build/libmath-1.dll -Name App -Version 1.0.0 `
#       -Out release -SelfSigned
#
# Steps: seed pack (payload + ZIP + installer) -> Authenticode sign -> verify
# signatures -> silent per-user install -> run -> uninstall -> write
# release.json with artifact hashes and the verification result.
#
# Production runs pass -CertificateThumbprint (and usually -TimestampServer);
# -SelfSigned creates a throwaway certificate for gates and local checks.

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Exe,
    [string[]]$Libs = @(),
    [Parameter(Mandatory = $true)][string]$Name,
    [string]$Version = '1.0.0',
    [string]$Out = '',
    [string]$Icon = '',
    [string]$Seedc = '',
    [string]$Iscc = '',
    [switch]$SelfSigned,
    [string]$CertificateThumbprint = '',
    [string]$TimestampServer = '',
    [string]$ExpectedOutput = '',
    [switch]$SkipInstall
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$Root = Split-Path -Parent $PSScriptRoot
function Fail([string]$message) {
    [Console]::Error.WriteLine("release: $message")
    exit 1
}

if (-not $IsWindows) { Fail 'the Windows release job runs on Windows only' }
if ([string]::IsNullOrWhiteSpace($Out)) { $Out = Join-Path (Get-Location) 'release' }
$Out = [System.IO.Path]::GetFullPath($Out)
if ([string]::IsNullOrWhiteSpace($Seedc)) { $Seedc = Join-Path $Root '.build/seedc.exe' }

$cert = $null
$installDir = Join-Path ([System.IO.Path]::GetTempPath()) ("seed-release-" + [guid]::NewGuid().ToString('N'))
try {
    if ($SelfSigned) {
        $cert = New-SelfSignedCertificate -Type CodeSigningCert `
            -Subject "CN=Seed Release Test $Name" -CertStoreLocation 'Cert:\CurrentUser\My'
        $CertificateThumbprint = $cert.Thumbprint
    }
    elseif (-not [string]::IsNullOrWhiteSpace($CertificateThumbprint)) {
        $cert = Get-Item -LiteralPath "Cert:\CurrentUser\My\$CertificateThumbprint" -ErrorAction SilentlyContinue
        if ($null -eq $cert) { Fail "certificate not found: $CertificateThumbprint" }
    }

    $PackExe = Join-Path $Root '.build/seed_pack.exe'
    if (-not (Test-Path -LiteralPath $PackExe -PathType Leaf)) {
        & $Seedc (Join-Path $Root 'tools/seed/seed_pack.sd') $PackExe windows
        if ($LASTEXITCODE -ne 0) { Fail 'seed pack tool build failed' }
    }
    $packCallArgs = @('--exe', $Exe, '--name', $Name, '--version', $Version,
                      '--out', $Out, '--installer', '--sign', '--seedc', $Seedc)
    if ($Libs.Count -gt 0) { $packCallArgs += @('--libs', ($Libs -join ',')) }
    if ($Icon) { $packCallArgs += @('--icon', $Icon) }
    if ($Iscc) { $packCallArgs += @('--iscc', $Iscc) }
    if ($CertificateThumbprint) { $packCallArgs += @('--cert-thumbprint', $CertificateThumbprint) }
    if ($TimestampServer) { $packCallArgs += @('--timestamp-server', $TimestampServer) }
    & $PackExe @packCallArgs
    if ($LASTEXITCODE -ne 0) { Fail 'seed pack failed' }

    $payload = Join-Path $Out "$Name-$Version-x86_64-windows"
    $setup = Join-Path $Out "$Name-$Version-setup.exe"
    $app = Join-Path $payload "$Name.exe"
    if (-not (Test-Path -LiteralPath $app -PathType Leaf)) { Fail "payload app missing: $app" }
    if (-not (Test-Path -LiteralPath $setup -PathType Leaf)) { Fail "installer missing: $setup" }

    $signed = @(Get-ChildItem -LiteralPath $payload -File |
                Where-Object { $_.Extension -in @('.exe', '.dll') }) + @(Get-Item -LiteralPath $setup)
    $artifacts = @()
    foreach ($file in $signed) {
        $sig = Get-AuthenticodeSignature -LiteralPath $file.FullName
        if ($null -eq $sig.SignerCertificate) { Fail "unsigned artifact: $($file.FullName)" }
        if ($CertificateThumbprint -and
            $sig.SignerCertificate.Thumbprint -ne $CertificateThumbprint) {
            Fail "wrong signer on $($file.FullName)"
        }
        $artifacts += [ordered]@{
            file = $file.Name
            sha256 = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
            bytes = $file.Length
            signer = $sig.SignerCertificate.Thumbprint
            status = $sig.Status.ToString()
        }
    }

    $installed = $false
    $output = ''
    if (-not $SkipInstall) {
        $install = Start-Process -FilePath $setup -Wait -PassThru -ArgumentList @(
            '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/CURRENTUSER', "/DIR=$installDir")
        if ($install.ExitCode -ne 0) { Fail "installer failed (exit $($install.ExitCode))" }
        $installedApp = Join-Path $installDir "$Name.exe"
        if (-not (Test-Path -LiteralPath $installedApp -PathType Leaf)) { Fail 'installer did not place the app' }
        $run = & $installedApp
        if ($LASTEXITCODE -ne 0) { Fail "installed app failed (exit $LASTEXITCODE)" }
        $output = ($run -join "`n")
        if ($ExpectedOutput -and $output -ne $ExpectedOutput) {
            Fail "unexpected output: [$output]"
        }
        $uninstaller = Join-Path $installDir 'unins000.exe'
        if (-not (Test-Path -LiteralPath $uninstaller -PathType Leaf)) { Fail 'uninstaller missing' }
        $uninstall = Start-Process -FilePath $uninstaller -Wait -PassThru -ArgumentList @(
            '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART')
        if ($uninstall.ExitCode -ne 0) { Fail "uninstaller failed (exit $($uninstall.ExitCode))" }
        $installed = $true
    }

    $record = [ordered]@{
        schema = 1
        name = $Name
        version = $Version
        target = 'x86_64-windows'
        signed = $true
        signer = $CertificateThumbprint
        installed = $installed
        output = $output
        artifacts = $artifacts
        generated = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
    }
    $recordPath = Join-Path $Out 'release.json'
    $record | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $recordPath -Encoding utf8NoBOM
    Write-Host "release: artifacts in $Out"
    Write-Host "release: record $recordPath"
}
finally {
    if (Test-Path -LiteralPath $installDir) {
        Remove-Item -LiteralPath $installDir -Recurse -Force -ErrorAction SilentlyContinue
    }
    if ($null -ne $cert) {
        Remove-Item -LiteralPath "Cert:\CurrentUser\My\$($cert.Thumbprint)" -Force -ErrorAction SilentlyContinue
    }
}

Write-Host 'release: ok'
exit 0
