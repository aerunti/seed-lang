#!/usr/bin/env pwsh
# generate_llms.ps1 -- generate llms.txt and llms-full.txt from the docs.
#
#   pwsh -NoProfile -File site/scripts/generate_llms.ps1
#
# Runs after sync_docs.ps1. llms.txt is a compact index; llms-full.txt
# concatenates the canonical documentation pages in site order.

[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$RepoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$DocsDir = Join-Path $RepoRoot 'site/content/docs'
$StaticDir = Join-Path $RepoRoot 'site/static'
if (-not (Test-Path -LiteralPath $DocsDir -PathType Container)) {
    [Console]::Error.WriteLine("generate-llms: docs directory not found: $DocsDir")
    exit 1
}
New-Item -ItemType Directory -Path $StaticDir -Force | Out-Null

$docs = @()
foreach ($file in (Get-ChildItem -LiteralPath $DocsDir -Filter '*.md' -File | Where-Object { $_.Name -notmatch '^_index' -and $_.Name -notmatch '\.pt-br\.md$' })) {
    $text = Get-Content -LiteralPath $file.FullName -Raw
    $fm = [regex]::Match($text, '(?s)^---\s*\r?\n(.*?)\r?\n---\s*\r?\n')
    $title = $file.BaseName
    $description = ''
    $body = $text
    if ($fm.Success) {
        $front = $fm.Groups[1].Value
        $tm = [regex]::Match($front, '(?m)^title:\s*"(.*)"\s*$')
        if ($tm.Success) { $title = $tm.Groups[1].Value }
        $dm = [regex]::Match($front, '(?m)^description:\s*"(.*)"\s*$')
        if ($dm.Success) { $description = $dm.Groups[1].Value }
        $body = $text.Substring($fm.Length)
    }
    $body = $body -replace '(?m)^> Canonical source:.*\r?\n', ''
    $body = $body.Trim()
    $weight = 1000
    $wm = [regex]::Match($text, '(?m)^weight:\s*(\d+)')
    if ($wm.Success) { $weight = [int]$wm.Groups[1].Value }
    $docs += [pscustomobject]@{
        Slug = $file.BaseName
        Title = $title
        Description = $description
        Weight = $weight
        Body = $body
    }
}
$docs = @($docs | Sort-Object Weight, Slug)

$version = (Get-Content -LiteralPath (Join-Path $RepoRoot 'VERSION') -Raw).Trim()
$index = [System.Collections.Generic.List[string]]::new()
$index.Add('# Seed')
$index.Add('')
$index.Add("> Seed is a small systems language (alpha, MIT). Current release: $version.")
$index.Add('> The pages below are generated from the canonical repository Markdown.')
$index.Add('')
$index.Add('## Documentation')
foreach ($doc in $docs) {
    $line = "- [$($doc.Title)](https://seed-lang.com/docs/$($doc.Slug)/)"
    if ($doc.Description) { $line += ": $($doc.Description)" }
    $index.Add($line)
}
$index.Add('')
$index.Add('## Install and releases')
$index.Add('- [Install](https://seed-lang.com/install/)')
$index.Add('- [Releases](https://seed-lang.com/releases/)')
$index.Add('- [Downloads](https://seed-lang.com/downloads/latest/)')
$index.Add('')
$index.Add('## Libraries')
$index.Add('- [seed-libs catalog](https://seed-lang.com/libs/)')
$index.Add('- [seed-libs source](https://github.com/aerunti/seed-libs)')
$index.Add('')
$index.Add('## Source and policy')
$index.Add('- [Compiler and documentation](https://github.com/aerunti/seed-lang)')
$index.Add('- [Privacy](https://seed-lang.com/privacy/)')
$index.Add('- [Code signing](https://seed-lang.com/signing/)')
$index.Add('- License: MIT')
$index.Add('')
[System.IO.File]::WriteAllText((Join-Path $StaticDir 'llms.txt'), ($index -join "`n"), [System.Text.UTF8Encoding]::new($false))

$full = [System.Collections.Generic.List[string]]::new()
$full.Add('# Seed documentation')
$full.Add('')
$full.Add("> Generated from the canonical repository Markdown. Version $version.")
$full.Add('')
$full.Add('## Contents')
foreach ($doc in $docs) { $full.Add("- $($doc.Title)") }
$full.Add('')
foreach ($doc in $docs) {
    $full.Add('---')
    $full.Add('')
    $full.Add("# $($doc.Title)")
    $full.Add('')
    if ($doc.Description) { $full.Add($doc.Description); $full.Add('') }
    $full.Add($doc.Body)
    $full.Add('')
}
[System.IO.File]::WriteAllText((Join-Path $StaticDir 'llms-full.txt'), ($full -join "`n"), [System.Text.UTF8Encoding]::new($false))

$indexBytes = (Get-Item -LiteralPath (Join-Path $StaticDir 'llms.txt')).Length
$fullBytes = (Get-Item -LiteralPath (Join-Path $StaticDir 'llms-full.txt')).Length
Write-Host "generate-llms: $($docs.Count) docs, llms.txt $indexBytes bytes, llms-full.txt $fullBytes bytes"
