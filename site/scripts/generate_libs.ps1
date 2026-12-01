#!/usr/bin/env pwsh
# generate_libs.ps1 -- build the seed-libs catalog and compatibility matrix.
#
#   pwsh -NoProfile -File site/scripts/generate_libs.ps1 -SeedLibs ../seed-libs
#
# Metadata comes from seed-libs/catalog.json (summary/status/platforms) plus
# each package's seed.toml (name/version/dependencies). The compiler version is
# the seed-lang VERSION. The output is site/data/libs.json, consumed by the
# libs-catalog shortcode.
#
# The site workflow checks out seed-libs and passes -SeedLibs seed-libs-src.

[CmdletBinding()]
param(
    [string]$SeedLibs = '',
    [string]$Out = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$RepoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
if ([string]::IsNullOrWhiteSpace($SeedLibs)) {
    $SeedLibs = Join-Path (Split-Path -Parent $RepoRoot) 'seed-libs'
}
$SeedLibs = [System.IO.Path]::GetFullPath($SeedLibs)
$CatalogPath = Join-Path $SeedLibs 'catalog.json'
if (-not (Test-Path -LiteralPath $CatalogPath -PathType Leaf)) {
    [Console]::Error.WriteLine("generate-libs: catalog not found: $CatalogPath")
    exit 1
}
if ([string]::IsNullOrWhiteSpace($Out)) {
    $Out = Join-Path $RepoRoot 'site/data/libs.json'
}
$Out = [System.IO.Path]::GetFullPath($Out)

$catalog = Get-Content -LiteralPath $CatalogPath -Raw | ConvertFrom-Json
$catalogNames = @($catalog.packages.PSObject.Properties.Name)

function Read-Version([string]$toml) {
    $m = [regex]::Match($toml, '(?m)^version\s*=\s*"([^"]+)"')
    if (-not $m.Success) { return '0.0.0' }
    return $m.Groups[1].Value
}

function Read-Dependencies([string]$toml) {
    $deps = @()
    $inDeps = $false
    foreach ($line in ($toml -split "`r?`n")) {
        $trim = $line.Trim()
        if ($trim -eq '[dependencies]') { $inDeps = $true; continue }
        if ($inDeps -and $trim.StartsWith('[')) { $inDeps = $false }
        if ($inDeps -and $trim -match '^([A-Za-z0-9_]+)\s*=\s*"([^"]*)"') {
            $deps += $Matches[1]
        }
    }
    return @($deps | Sort-Object -Unique)
}

$rootToml = Get-Content -LiteralPath (Join-Path $SeedLibs 'seed.toml') -Raw
$libraryVersion = Read-Version $rootToml
$compilerVersion = (Get-Content -LiteralPath (Join-Path $RepoRoot 'VERSION') -Raw).Trim()

$packages = @()
$seen = @{}
foreach ($dir in (Get-ChildItem -LiteralPath $SeedLibs -Directory | Sort-Object Name)) {
    $tomlPath = Join-Path $dir.FullName 'seed.toml'
    if (-not (Test-Path -LiteralPath $tomlPath -PathType Leaf)) { continue }
    $toml = Get-Content -LiteralPath $tomlPath -Raw
    $nameMatch = [regex]::Match($toml, '(?m)^name\s*=\s*"([^"]+)"')
    if (-not $nameMatch.Success) { continue }
    $name = $nameMatch.Groups[1].Value
    if (-not ($catalogNames -contains $name)) {
        [Console]::Error.WriteLine("generate-libs: $name has no entry in catalog.json")
        exit 1
    }
    $meta = $catalog.packages.$name
    $platforms = @($meta.platforms)
    if ($platforms.Count -eq 0) {
        [Console]::Error.WriteLine("generate-libs: $name has no platforms in catalog.json")
        exit 1
    }
    $seen[$name] = $true
    $packages += [ordered]@{
        name = $name
        version = (Read-Version $toml)
        kind = 'lib'
        status = $meta.status
        summary = $meta.summary
        notes = $meta.notes
        platforms = $platforms
        dependencies = @(Read-Dependencies $toml)
        tests = (Test-Path -LiteralPath (Join-Path $dir.FullName 'tests') -PathType Container)
        source = "src/$name.sd"
        url = "https://github.com/aerunti/seed-libs/tree/main/$name"
    }
}
$missing = @($catalogNames | Where-Object { -not $seen.ContainsKey($_) })
if ($missing.Count -gt 0) {
    [Console]::Error.WriteLine("generate-libs: catalog entries without a package: $($missing -join ', ')")
    exit 1
}
$packages = @($packages | Sort-Object { $_.name })

$platforms = @('linux-x86_64', 'macos-arm64', 'windows-x86_64')
$labels = [ordered]@{
    'linux-x86_64' = 'Linux x86-64'
    'macos-arm64' = 'macOS arm64'
    'windows-x86_64' = 'Windows x86-64'
}
$matrix = [ordered]@{}
foreach ($platform in $platforms) {
    $matrix[$platform] = @($packages | Where-Object { $_.platforms -contains $platform } |
        ForEach-Object { $_.name })
}
$statusCounts = [ordered]@{}
foreach ($status in @('starter', 'specialized', 'experimental')) {
    $statusCounts[$status] = @($packages | Where-Object { $_.status -eq $status }).Count
}

$result = [ordered]@{
    schema = 1
    library_version = $libraryVersion
    compiler_version = $compilerVersion
    generated_from = 'seed-libs/catalog.json + */seed.toml'
    platform_labels = $labels
    status_counts = $statusCounts
    packages = $packages
    matrix = $matrix
}
New-Item -ItemType Directory -Path (Split-Path -Parent $Out) -Force | Out-Null
$result | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $Out -Encoding utf8NoBOM
Write-Host "generate-libs: $($packages.Count) packages, seed-libs $libraryVersion, compiler $compilerVersion"
foreach ($platform in $platforms) {
    Write-Host "  ${platform}: $($matrix[$platform].Count)"
}
Write-Host "generate-libs: $Out"
