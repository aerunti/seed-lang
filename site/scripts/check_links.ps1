#!/usr/bin/env pwsh
# check_links.ps1 -- fail the site build on broken internal links.
#
#   pwsh -NoProfile -File site/scripts/check_links.ps1 -PublicDir public
#
# Only local href/src values are checked. /downloads/ is served outside the
# site release by the deploy step, so it is checked on the server, not here.

[CmdletBinding()]
param(
    [string]$PublicDir = 'public'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$Root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
if (-not [System.IO.Path]::IsPathRooted($PublicDir)) {
    $PublicDir = Join-Path $Root $PublicDir
}
$PublicDir = [System.IO.Path]::GetFullPath($PublicDir)
if (-not (Test-Path -LiteralPath $PublicDir -PathType Container)) {
    [Console]::Error.WriteLine("check-links: public directory not found: $PublicDir")
    exit 1
}

$broken = [System.Collections.Generic.List[string]]::new()
$files = @(Get-ChildItem -LiteralPath $PublicDir -Recurse -Filter '*.html' -File)
foreach ($file in $files) {
    $html = [System.IO.File]::ReadAllText($file.FullName)
    foreach ($match in [regex]::Matches($html, '(?:href|src)="(/[^"#?]*)')) {
        $path = $match.Groups[1].Value
        if ($path.StartsWith('/downloads/')) { continue }
        $candidate = if ($path -eq '/') {
            Join-Path $PublicDir 'index.html'
        } else {
            $rel = $path.TrimStart('/')
            $candidate = Join-Path $PublicDir $rel
            if (Test-Path -LiteralPath $candidate -PathType Container) {
                $candidate = Join-Path $candidate 'index.html'
            } elseif (-not [System.IO.Path]::HasExtension($candidate)) {
                $candidate = Join-Path $candidate 'index.html'
            }
            $candidate
        }
        if (-not (Test-Path -LiteralPath $candidate -PathType Leaf)) {
            $broken.Add("$($file.FullName): $path")
        }
    }
}

if ($broken.Count -gt 0) {
    [Console]::Error.WriteLine("check-links: $($broken.Count) broken internal link(s)")
    foreach ($item in $broken) { [Console]::Error.WriteLine("  $item") }
    exit 1
}
Write-Host "check-links: ok ($($files.Count) pages, no broken internal links)"
