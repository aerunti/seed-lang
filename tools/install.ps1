# Seed installer for Windows: downloads the latest release for x86-64,
# verifies its SHA-256 against SHA256SUMS, unpacks it under $env:SEED_HOME
# (%USERPROFILE%\.seed) and, when the release is signed by the project's
# self-signed certificate, offers to trust that certificate so Smart App
# Control and SmartScreen accept the toolchain.
#
#   powershell -ExecutionPolicy Bypass -File install.ps1
#   powershell -ExecutionPolicy Bypass -File install.ps1 -Yes      # no prompts
#   powershell -ExecutionPolicy Bypass -File install.ps1 -NoRoot   # never touch the trust store
#   $env:SEED_VERSION = "0.1.6-alpha"; ...
#
# The certificate is shipped inside the checksummed archive, so its
# integrity is covered by SHA256SUMS; nothing is fetched out of band.
param(
    [switch]$Yes,
    [switch]$NoRoot
)
$ErrorActionPreference = "Stop"

$origin = if ($env:SEED_ORIGIN) { $env:SEED_ORIGIN } else { "https://seed-lang.com" }
$homeDir = if ($env:SEED_HOME) { $env:SEED_HOME } else { Join-Path $env:USERPROFILE ".seed" }
$channel = if ($env:SEED_VERSION) { $env:SEED_VERSION } else { "latest" }
$base = "$origin/downloads/$channel"
$target = "windows-x86_64"

function Test-Elevated {
    $principal = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Add-RootCertificate([string]$path) {
    if (Test-Elevated) {
        & certutil.exe -addstore -f Root $path | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "certutil -addstore failed ($LASTEXITCODE)" }
    } else {
        $p = Start-Process -FilePath certutil.exe -ArgumentList @("-addstore", "-f", "Root", $path) `
            -Verb RunAs -Wait -PassThru
        if ($p.ExitCode -ne 0) { throw "certutil -addstore failed ($($p.ExitCode))" }
    }
}

$tmp = Join-Path ([System.IO.Path]::GetTempPath()) ("seed-install-" + [guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $tmp | Out-Null
try {
    Write-Host "seed: reading $base/release.json"
    $manifestPath = Join-Path $tmp "release.json"
    Invoke-WebRequest -UseBasicParsing -Uri "$base/release.json" -OutFile $manifestPath
    $manifest = Get-Content -Raw $manifestPath | ConvertFrom-Json
    $version = $manifest.version
    if (-not $version) { throw "release.json has no version" }
    $archive = "seed-$version-$target.zip"

    Write-Host "seed: downloading $archive"
    $archivePath = Join-Path $tmp $archive
    Invoke-WebRequest -UseBasicParsing -Uri "$base/$archive" -OutFile $archivePath
    $sumsPath = Join-Path $tmp "SHA256SUMS"
    Invoke-WebRequest -UseBasicParsing -Uri "$base/SHA256SUMS" -OutFile $sumsPath

    $line = Get-Content $sumsPath | Where-Object { $_ -match [regex]::Escape(" $archive") } | Select-Object -First 1
    if (-not $line) { throw "$archive is not in SHA256SUMS" }
    $want = ($line -split "\s+")[0].ToLower()
    $got = (Get-FileHash -Algorithm SHA256 -Path $archivePath).Hash.ToLower()
    if ($want -ne $got) { throw "checksum mismatch" }

    New-Item -ItemType Directory -Force -Path $homeDir | Out-Null
    Expand-Archive -Path $archivePath -DestinationPath $homeDir -Force
    # Mark-of-the-Web would make SmartScreen warn on every run of an otherwise
    # trusted toolchain; the archive is checksum-verified above.
    Get-ChildItem -Path $homeDir -Recurse -File | Unblock-File -ErrorAction SilentlyContinue

    # Signature: a signed release names the project's certificate. If this
    # machine does not trust it yet (self-signed alpha releases), offer to add
    # it to Trusted Root, which is what Smart App Control checks. The certificate
    # comes from the verified archive.
    $seedc = Join-Path $homeDir "lib\seed\seedc.exe"
    $cerPath = Join-Path $homeDir "share\seed\seed-release-signing.cer"
    if ((Test-Path $seedc) -and (Test-Path $cerPath)) {
        $sig = Get-AuthenticodeSignature -FilePath $seedc
        if ($sig.Status -ne "Valid") {
            if ($sig.Status -eq "HashMismatch") {
                throw "the compiler signature does not match its contents"
            }
            Write-Host "seed: the toolchain is signed by $($sig.SignerCertificate.Subject)"
            Write-Host "      but this machine does not trust that certificate yet."
            if ($NoRoot) {
                Write-Host "seed: -NoRoot given; Smart App Control may block the compiler."
            } else {
                $go = $Yes
                if (-not $Yes) {
                    $answer = Read-Host "Trust this certificate as a root on this machine? [Y/n]"
                    $go = ($answer -eq "" -or $answer -match "^[Yy]")
                }
                if ($go) {
                    Write-Host "seed: adding the certificate to Trusted Root (administrator approval)"
                    Add-RootCertificate $cerPath
                    $sig = Get-AuthenticodeSignature -FilePath $seedc
                    if ($sig.Status -ne "Valid") {
                        Write-Host "seed: signature still not valid ($($sig.Status)); continuing."
                    } else {
                        Write-Host "seed: certificate trusted"
                    }
                } else {
                    Write-Host "seed: skipped; Smart App Control may block the compiler."
                }
            }
        }
    }

    $seedExe = Join-Path $homeDir "bin\seed.exe"
    $libDir = Join-Path $homeDir "lib\seed"
    # The dispatcher resolves lib/seed from SEED_ROOT, the same variable
    # bin\seed.cmd sets; PATHEXT runs seed.exe first, so persist it for the
    # user or `seed` only works from inside the install directory.
    [Environment]::SetEnvironmentVariable("SEED_ROOT", $libDir, "User")
    $env:SEED_ROOT = $libDir
    if (Test-Path $seedExe) {
        try { & $seedExe --version } catch { Write-Host "seed: could not run $seedExe" }
    }
    Write-Host "seed: $version installed in $homeDir"
    $userPath = [Environment]::GetEnvironmentVariable("Path", "User")
    if ($userPath -notlike "*$homeDir\bin*") {
        Write-Host "seed: add it to your PATH for this session and the future ones:"
        Write-Host "  `$env:PATH = `"$homeDir\bin;`$env:PATH`""
        Write-Host "  [Environment]::SetEnvironmentVariable('Path', `"$homeDir\bin;`" + [Environment]::GetEnvironmentVariable('Path', 'User'), 'User')"
    }
} finally {
    Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
}
