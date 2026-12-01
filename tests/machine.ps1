#!/usr/bin/env pwsh
# machine.ps1 - installer preflight and per-machine layout gate.
#
# The generated installer verifies its own Authenticode signature before
# copying anything: a tampered setup is refused for every scope, and a
# machine-wide install additionally requires a trusted signature. This gate
# exercises the refusal path and the per-user install; with -Elevate it
# relaunches itself through the Windows UAC prompt and performs a real
# per-machine install, otherwise it asserts the generated contract.

[CmdletBinding()]
param(
    [string]$Seedc = '',
    [string]$Iscc = '',
    [string]$Work = '',
    [switch]$Elevate,
    [switch]$NoElevate
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$Root = Split-Path -Parent $PSScriptRoot
if (-not $IsWindows) {
    Write-Host 'machine: skipped (requires Windows)'
    exit 0
}
if ([string]::IsNullOrWhiteSpace($Seedc)) { $Seedc = Join-Path $Root '.build/seedc.exe' }
if (-not (Test-Path -LiteralPath $Seedc -PathType Leaf)) {
    [Console]::Error.WriteLine("machine: seedc not found: $Seedc")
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
    Write-Host 'machine: skipped (Inno Setup not installed)'
    exit 0
}

function Fail([string]$message) {
    [Console]::Error.WriteLine("machine: FAIL - $message")
    exit 1
}

# The per-machine branch needs an elevated process. A normal Inno install shows
# the usual UAC consent dialog when the user picks "all users"; this gate does
# the same thing on request: -Elevate relaunches the script through UAC, the
# user confirms the prompt, and the elevated child runs the full check.
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$isAdmin = ([Security.Principal.WindowsPrincipal]::new($identity)).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator)

if (-not $isAdmin -and $Elevate) {
    function QuoteArg([string]$value) {
        if ($value -match '\s') { return '"' + $value + '"' }
        return $value
    }
    $pwsh = (Get-Process -Id $PID).Path
    $childArgs = @('-NoProfile', '-File', (QuoteArg $PSCommandPath), '-Elevate',
                   '-Seedc', (QuoteArg $Seedc), '-Iscc', (QuoteArg $Iscc))
    if ($PSBoundParameters.ContainsKey('Work')) {
        $childArgs += @('-Work', (QuoteArg $Work))
    }
    Write-Host 'machine: requesting administrator approval (confirm the Windows UAC prompt)'
    try {
        $child = Start-Process -FilePath $pwsh -Verb RunAs -ArgumentList $childArgs -Wait -PassThru
    }
    catch {
        Fail "elevation was not granted: $($_.Exception.Message)"
    }
    if ($child.ExitCode -ne 0) { Fail "the elevated gate failed (exit $($child.ExitCode))" }
    Write-Host 'machine: ok (elevated run)'
    exit 0
}

$cleanup = $false
if ([string]::IsNullOrWhiteSpace($Work)) {
    $Work = Join-Path ([System.IO.Path]::GetTempPath()) ("seed-machine-" + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $Work | Out-Null
    $cleanup = $true
}

$cert = $null
try {
    Set-Content -LiteralPath (Join-Path $Work 'libmath.sd') -Value @'
pub fn seed_add(a: int, b: int) -> int { return a + b; }
'@
    Set-Content -LiteralPath (Join-Path $Work 'app.sd') -Value @'
extern fn seed_add(a: int, b: int) -> int from "libmath-1.dll";
fn main() { unsafe { print(seed_add(2, 3)); } }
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

    $cert = New-SelfSignedCertificate -Type CodeSigningCert `
        -Subject 'CN=Seed Machine Test' -CertStoreLocation 'Cert:\CurrentUser\My'
    $dist = Join-Path $Work 'dist'
    & (Join-Path $Root 'tools/seed_pack.ps1') -Exe (Join-Path $Work 'app.exe') `
        -Libs (Join-Path $Work 'libmath-1.dll') -Name 'MachineDemo' -Version '1.0.0' `
        -Out $dist -Installer -Iscc $Iscc -Seedc $Seedc `
        -Sign -CertificateThumbprint $cert.Thumbprint
    if ($LASTEXITCODE -ne 0) { Fail 'seed pack failed' }

    $setup = Join-Path $dist 'MachineDemo-1.0.0-setup.exe'
    $iss = Join-Path $dist 'MachineDemo.iss'
    $script = Get-Content -LiteralPath $iss -Raw
    foreach ($needle in @('DefaultDirName={autopf}\MachineDemo',
                          'PrivilegesRequiredOverridesAllowed=dialog commandline',
                          'function PrepareToInstall(var NeedsRestart: Boolean): String;',
                          'A machine-wide install requires a valid, trusted signature.',
                          'IsAdminInstallMode()')) {
        if (-not $script.Contains($needle)) { Fail "the generated script lacks: $needle" }
    }

    # Per-user install passes the preflight (signed, self-signed is accepted
    # for a per-user dev install: state 3).
    $userDir = Join-Path $Work 'user-install'
    $userLog = Join-Path $Work 'user.log'
    $user = Start-Process -FilePath $setup -Wait -PassThru -ArgumentList @(
        '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/CURRENTUSER',
        "/DIR=$userDir", "/LOG=$userLog")
    if ($user.ExitCode -ne 0) {
        if (Test-Path -LiteralPath $userLog) {
            Get-Content -LiteralPath $userLog | Select-String -Pattern 'PrepareToInstall|signature|error' |
                Select-Object -First 6 | ForEach-Object { [Console]::Error.WriteLine($_.Line) }
        }
        Fail "signed per-user install failed (exit $($user.ExitCode))"
    }
    if (-not (Test-Path -LiteralPath (Join-Path $userDir 'Seed.libmath-1.dll.manifest') -PathType Leaf)) {
        Fail 'the per-user install has no side-by-side manifest'
    }
    $uninst = Join-Path $userDir 'unins000.exe'
    if (Test-Path -LiteralPath $uninst) {
        Start-Process -FilePath $uninst -Wait -ArgumentList @('/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART') | Out-Null
    }

    # Tampering the setup must be refused before any file is copied.
    $bad = Join-Path $Work 'tampered-setup.exe'
    $bytes = [System.IO.File]::ReadAllBytes($setup)
    $bytes[0x210] = $bytes[0x210] -bxor 0xFF
    [System.IO.File]::WriteAllBytes($bad, $bytes)
    $badDir = Join-Path $Work 'bad-install'
    $badLog = Join-Path $Work 'bad.log'
    $badRun = Start-Process -FilePath $bad -Wait -PassThru -ArgumentList @(
        '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/CURRENTUSER',
        "/DIR=$badDir", "/LOG=$badLog")
    if ($badRun.ExitCode -eq 0) { Fail 'the installer accepted a tampered setup' }
    if (Test-Path -LiteralPath $badDir) {
        $left = @(Get-ChildItem -LiteralPath $badDir -ErrorAction SilentlyContinue)
        if ($left.Count -gt 0) { Fail 'the tampered setup copied files before failing' }
    }

    # Machine mode: with an elevated runner install and verify the Program
    # Files registry/layout; otherwise assert the elevation contract.
    if ($isAdmin -and -not $NoElevate) {
        # A machine-wide install requires a valid, trusted signature. Trust the
        # throwaway certificate for the duration of the check, then install to
        # the machine scope and verify the per-machine side-by-side layout.
        $cer = Join-Path $Work 'seed-machine.cer'
        Export-Certificate -Cert $cert -FilePath $cer | Out-Null
        $trusted = Import-Certificate -FilePath $cer -CertStoreLocation 'Cert:\LocalMachine\Root'
        try {
            $machineDir = Join-Path $Work 'machine-install'
            $machineLog = Join-Path $Work 'machine.log'
            $machine = Start-Process -FilePath $setup -Wait -PassThru -ArgumentList @(
                '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/ALLUSERS',
                "/DIR=$machineDir", "/LOG=$machineLog")
            if ($machine.ExitCode -ne 0) { Fail "per-machine install failed (exit $($machine.ExitCode))" }
            if (-not (Test-Path -LiteralPath (Join-Path $machineDir 'Seed.libmath-1.dll.manifest') -PathType Leaf)) {
                Fail 'the per-machine install has no side-by-side manifest'
            }
            $machineApp = Join-Path $machineDir 'MachineDemo.exe'
            if (-not (Test-Path -LiteralPath $machineApp -PathType Leaf)) {
                Fail 'the per-machine install has no app'
            }
            $machineOut = & $machineApp
            if ($LASTEXITCODE -ne 0 -or (($machineOut -join "`n") -ne '5')) {
                Fail "the per-machine app failed: [$($machineOut -join ',')]"
            }
            $entry = Get-ChildItem 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall' |
                Where-Object { (Get-ItemProperty $_.PSPath).DisplayName -eq 'MachineDemo' } |
                Select-Object -First 1
            if ($null -eq $entry) { Fail 'the per-machine install has no uninstall entry' }
            $machineUninst = Join-Path $machineDir 'unins000.exe'
            if (Test-Path -LiteralPath $machineUninst) {
                Start-Process -FilePath $machineUninst -Wait -ArgumentList @('/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART') | Out-Null
            }
        }
        finally {
            Remove-Item -LiteralPath "Cert:\LocalMachine\Root\$($trusted.Thumbprint)" -Force -ErrorAction SilentlyContinue
        }
        Write-Host 'machine: per-machine install and side-by-side layout verified (elevated runner)'
    }
    else {
        # Not elevated: a machine-scope install cannot run here without a UAC
        # prompt. The generated script gates it on admin mode
        # (IsAdminInstallMode) plus a trusted signature, which the
        # tampered-setup check above already exercises for the refusal path.
        # Rerun with -Elevate to confirm the UAC prompt and run it for real.
        if ($NoElevate) {
            Write-Host 'machine: per-machine install skipped on this runner (contract asserted)'
        } else {
            Write-Host 'machine: per-machine install requires elevation; rerun with -Elevate to confirm the UAC prompt (contract asserted)'
        }
    }
}
finally {
    if ($null -ne $cert) {
        Remove-Item -LiteralPath "Cert:\CurrentUser\My\$($cert.Thumbprint)" -Force -ErrorAction SilentlyContinue
    }
    if ($cleanup) { Remove-Item -LiteralPath $Work -Recurse -Force -ErrorAction SilentlyContinue }
}

Write-Host 'machine: ok'
exit 0
