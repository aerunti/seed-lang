#!/usr/bin/env pwsh
# release_manifest.ps1 -- assemble the per-target records into one release.
#
#   pwsh -NoProfile -File tools/release_manifest.ps1 -Dist dist
#
# Outputs dist/release.json (the site/release index consumes it) and
# dist/SHA256SUMS. Refuses missing archives, hash mismatches or mixed
# versions/commits.

[CmdletBinding()]
param(
    [string]$Dist = 'dist'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$Root = Split-Path -Parent $PSScriptRoot
if (-not [System.IO.Path]::IsPathRooted($Dist)) { $Dist = Join-Path $Root $Dist }
$Dist = [System.IO.Path]::GetFullPath($Dist)
function Fail([string]$message) {
    [Console]::Error.WriteLine("release-manifest: $message")
    exit 1
}
if (-not (Test-Path -LiteralPath $Dist -PathType Container)) { Fail "dist directory not found: $Dist" }

$records = @(Get-ChildItem -LiteralPath $Dist -Filter 'release-*.json' -File |
    Sort-Object Name | ForEach-Object { Get-Content -LiteralPath $_.FullName -Raw | ConvertFrom-Json })
if ($records.Count -eq 0) { Fail 'no release-<target>.json records found' }

$versions = @($records | ForEach-Object { $_.version } | Sort-Object -Unique)
if ($versions.Count -ne 1) { Fail "mixed versions: $($versions -join ', ')" }
$commits = @($records | ForEach-Object { $_.commit } | Sort-Object -Unique)
if ($commits.Count -ne 1) { Fail "mixed commits: $($commits -join ', ')" }
$version = $versions[0]
$commit = $commits[0]

$artifacts = @()
foreach ($record in $records) {
    $archive = Join-Path $Dist $record.archive
    if (-not (Test-Path -LiteralPath $archive -PathType Leaf)) {
        Fail "missing archive for $($record.target): $($record.archive)"
    }
    $hash = (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($hash -ne $record.sha256) {
        Fail "hash mismatch for $($record.target): expected $($record.sha256), got $hash"
    }
    $bytes = (Get-Item -LiteralPath $archive).Length
    if ($bytes -ne $record.bytes) {
        Fail "size mismatch for $($record.target): expected $($record.bytes), got $bytes"
    }
    $artifacts += [ordered]@{
        target = $record.target
        archive = $record.archive
        sha256 = $hash
        bytes = $bytes
        compiler_version = $record.compiler_version
        smoke = $record.smoke
        signing = $record.signing
    }
}
$artifacts = @($artifacts | Sort-Object { $_.target })

$builtAt = ($records | ForEach-Object { $_.built_at } | Sort-Object | Select-Object -Last 1)
$signing = if (@($artifacts | Where-Object { $_.signing -ne 'unsigned' }).Count -eq 0) {
    'unsigned'
} else { 'mixed' }

$manifest = [ordered]@{
    schema = 1
    version = $version
    commit = $commit
    built_at = $builtAt
    signing = $signing
    artifacts = $artifacts
}
$manifestPath = Join-Path $Dist 'release.json'
$manifest | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $manifestPath -Encoding utf8NoBOM

$sumsPath = Join-Path $Dist 'SHA256SUMS'
$sums = $artifacts | ForEach-Object { "$($_.sha256)  $($_.archive)" }
Set-Content -LiteralPath $sumsPath -Value $sums -Encoding utf8NoBOM

Write-Host "release-manifest: $version ($commit)"
foreach ($artifact in $artifacts) {
    Write-Host "  $($artifact.target): $($artifact.archive) $($artifact.sha256)"
}
Write-Host "release-manifest: $manifestPath"
Write-Host "release-manifest: $sumsPath"
