# Seed installer for Windows: downloads the latest release for x86-64,
# verifies its SHA-256 against SHA256SUMS and unpacks it under $env:SEED_HOME
# (%USERPROFILE%\.seed).
#
#   pwsh -NoProfile -File install.ps1
#   $env:SEED_VERSION = "0.1.4-alpha"; pwsh -NoProfile -File install.ps1
#
# The artifacts are unsigned (alpha), so the checksum proves integrity, not
# authorship: it comes from the same origin as the archive.
$ErrorActionPreference = "Stop"

$origin = if ($env:SEED_ORIGIN) { $env:SEED_ORIGIN } else { "https://seed-lang.com" }
$homeDir = if ($env:SEED_HOME) { $env:SEED_HOME } else { Join-Path $env:USERPROFILE ".seed" }
$channel = if ($env:SEED_VERSION) { $env:SEED_VERSION } else { "latest" }
$base = "$origin/downloads/$channel"
$target = "windows-x86_64"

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

    $seedExe = Join-Path $homeDir "bin\seed.exe"
    if (Test-Path $seedExe) { & $seedExe --version }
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
