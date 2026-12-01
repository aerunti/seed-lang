#!/usr/bin/env pwsh
# sync_docs.ps1 -- render the canonical repository Markdown into the Hugo site.
#
#   pwsh -NoProfile -File site/scripts/sync_docs.ps1
#
# The repository docs stay the single source of truth. This script copies the
# selected files, adds front matter, strips the leading H1 (the layout prints
# the title) and rewrites relative links:
#   * links to another generated doc become /docs/<slug>/
#   * links to source/spec/examples/tools become GitHub blob/tree URLs
#   * links to the seed-libs sibling become seed-libs GitHub URLs
# Generated files are ignored by git; the site build runs this script first.
# The _index.md page is hand-written and is not touched.

[CmdletBinding()]
param(
    [string]$RepoRoot = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if ([string]::IsNullOrWhiteSpace($RepoRoot)) {
    $RepoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
}
$RepoRoot = [System.IO.Path]::GetFullPath($RepoRoot)
$SiteRoot = Join-Path $RepoRoot 'site'
$DocsDir = Join-Path $SiteRoot 'content/docs'
New-Item -ItemType Directory -Path $DocsDir -Force | Out-Null

$docs = @(
    [pscustomobject]@{ Source = 'docs/START_HERE.md';          Slug = 'start';          Title = 'Start here';                 Weight = 10;  Description = 'The six program shapes, the memory rule, containers, Result/Option and the compiler refusals.' }
    [pscustomobject]@{ Source = 'docs/LANGUAGE.md';            Slug = 'language';       Title = 'Language guide';             Weight = 20;  Description = 'Syntax, types, ownership, builtins and the rules the compiler enforces.' }
    [pscustomobject]@{ Source = 'docs/TOOLS.md';               Slug = 'tools';          Title = 'Tools';                      Weight = 30;  Description = 'seed new, check, build, run, test, pkg, seed.toml and the installed layout.' }
    [pscustomobject]@{ Source = 'docs/WINDOWS.md';             Slug = 'windows';        Title = 'Windows x86-64';             Weight = 40;  Description = 'Install the release or build from source with PowerShell 7, projects, libraries and troubleshooting.' }
    [pscustomobject]@{ Source = 'docs/PLATFORMS.md';           Slug = 'platforms';      Title = 'Platforms and release strategy'; Weight = 50;  Description = 'Target matrix, support levels, CI roles, signing and the seed-libs boundary.' }
    [pscustomobject]@{ Source = 'docs/SHARED_LIBS_PLAN.md';    Slug = 'shared-libs';    Title = 'Shared libraries';           Weight = 60;  Description = 'Versioned shared libraries, the store key and the static exception.' }
    [pscustomobject]@{ Source = 'docs/CODE_SIGNING.md';        Slug = 'code-signing';   Title = 'Code signing';               Weight = 70;  Description = 'Authenticode, the free open-source route, costs and the verification policy.' }
    [pscustomobject]@{ Source = 'docs/DEVELOPMENT.md';         Slug = 'development';    Title = 'Development guide';          Weight = 80;  Description = 'Compiler layout, builds, gates and the review workflow.' }
    [pscustomobject]@{ Source = 'docs/BENCHMARKS.md';          Slug = 'benchmarks';     Title = 'Benchmarks';                 Weight = 90;  Description = 'Methods, accepted records and the current measurements.' }
    [pscustomobject]@{ Source = 'docs/DECISIONS.md';           Slug = 'decisions';      Title = 'Decisions';                  Weight = 100; Description = 'Design constraints, rationale and the decision records.' }
    [pscustomobject]@{ Source = 'BUILDING.md';                 Slug = 'building';       Title = 'Building and testing';       Weight = 110; Description = 'Bootstrap, toolchain, gates and reference measurements.' }
    [pscustomobject]@{ Source = 'ROADMAP.md';                  Slug = 'roadmap';        Title = 'Roadmap';                    Weight = 120; Description = 'Current priorities, open work and the evidence required for support.' }
    [pscustomobject]@{ Source = 'CHANGELOG.md';                Slug = 'changelog';      Title = 'Changelog';                  Weight = 130; Description = 'Notable changes and the known limitations of each alpha release.' }
    [pscustomobject]@{ Source = 'REQUIREMENTS.md';             Slug = 'requirements';   Title = 'Requirements';               Weight = 140; Description = 'Host prerequisites for Linux, macOS and Windows.' }
    [pscustomobject]@{ Source = 'CONTRIBUTING.md';             Slug = 'contributing';   Title = 'Contributing';               Weight = 150; Description = 'Scope, design rules, DCO sign-off, gates and pull requests.' }
    [pscustomobject]@{ Source = 'docs/WINDOWS_SUPPORT.md';     Slug = 'windows-support'; Title = 'Windows support';            Weight = 160; Description = 'The supported Windows subset and the documented gaps.' }
    [pscustomobject]@{ Source = 'PORT_MACOS_ARM64.md';         Slug = 'macos-arm64';    Title = 'macOS arm64 port';           Weight = 170; Description = 'The current macOS arm64 port status and milestones.' }
)

$repoUrl = 'https://github.com/aerunti/seed-lang'
$libsUrl = 'https://github.com/aerunti/seed-libs'
$bySource = @{}
foreach ($doc in $docs) { $bySource[$doc.Source] = $doc }

function Get-GitHubKind([string]$path) {
    if ($path.EndsWith('/')) { return 'tree' }
    $leaf = ($path -split '/')[-1]
    if ($leaf -match '\.') { return 'blob' }
    return 'tree'
}

function Resolve-Target([string]$target, [string]$source) {
    if ($target -match '^(https?://|mailto:|#|/)') { return $target }

    $anchor = ''
    $path = $target
    $hash = $target.IndexOf('#')
    if ($hash -ge 0) {
        $path = $target.Substring(0, $hash)
        $anchor = $target.Substring($hash)
    }
    if ([string]::IsNullOrWhiteSpace($path)) { return $target }

    # Sibling repositories are not under the site.
    if ($path -match '^\.\./(seed-libs|libs)(/|$)') {
        $rel = $path -replace '^\.\./(seed-libs|libs)/?', ''
        if ([string]::IsNullOrWhiteSpace($rel)) { return "$libsUrl$anchor" }
        $kind = Get-GitHubKind $rel
        return "$libsUrl/$kind/main/$rel$anchor"
    }
    if ($path -match '^\.\./seed-lang(/|$)') {
        $rel = $path -replace '^\.\./seed-lang/?', ''
        if ([string]::IsNullOrWhiteSpace($rel)) { return "$repoUrl$anchor" }
        $kind = Get-GitHubKind $rel
        return "$repoUrl/$kind/main/$rel$anchor"
    }

    $p = $path
    if ($source -like 'docs/*') {
        if ($p.StartsWith('../')) {
            $p = $p.Substring(3)
        }
        elseif (-not $p.StartsWith('./')) {
            $p = "docs/$p"
        }
    }
    $p = $p -replace '^\./', ''
    while ($p.StartsWith('../')) { $p = $p.Substring(3) }
    if ($p -eq '') { return "$repoUrl/tree/main/$anchor" }

    if ($bySource.ContainsKey($p)) {
        return "/docs/$($bySource[$p].Slug)/$anchor"
    }

    $kind = Get-GitHubKind $p
    return "$repoUrl/$kind/main/$p$anchor"
}

function Run-Sync {
    $generated = 0
    foreach ($doc in $docs) {
        $sourcePath = Join-Path $RepoRoot ($doc.Source -replace '/', [System.IO.Path]::DirectorySeparatorChar)
        if (-not (Test-Path -LiteralPath $sourcePath -PathType Leaf)) {
            Write-Host "sync-docs: skipped missing $($doc.Source)"
            continue
        }
        $text = Get-Content -LiteralPath $sourcePath -Raw
        if ($text -match '(?s)^---\s*\r?\n.*?\r?\n---\s*\r?\n') {
            $text = $text -replace '(?s)^---\s*\r?\n.*?\r?\n---\s*\r?\n', ''
        }
        $h1 = [regex]::Match($text, '(?m)^#\s+(.+?)\s*$')
        $title = $doc.Title
        if ($h1.Success) {
            $title = $h1.Groups[1].Value.Trim()
            $text = $text.Remove($h1.Index, $h1.Length).TrimStart()
        }
        $text = [regex]::Replace($text, '(!?\[[^\]]*\]\()([^)\s]+)(\))', {
            param($m)
            $resolved = Resolve-Target $m.Groups[2].Value $doc.Source
            "$($m.Groups[1].Value)$resolved$($m.Groups[3].Value)"
        })
        $description = $doc.Description -replace '"', "'"
        $titleYaml = $title -replace '"', "'"
        $banner = "> Canonical source: [$($doc.Source)]($repoUrl/blob/main/$($doc.Source)). " +
            "This page is generated for the site; edit the source, not this copy.`n`n"
        $out = "---`n" +
            "title: `"$titleYaml`"`n" +
            "description: `"$description`"`n" +
            "weight: $($doc.Weight)`n" +
            "generated: true`n" +
            "---`n`n" +
            $banner + $text.TrimEnd() + "`n"
        $outPath = Join-Path $DocsDir ($doc.Slug + '.md')
        [System.IO.File]::WriteAllText($outPath, $out, [System.Text.UTF8Encoding]::new($false))
        $generated++
    }
    Write-Host "sync-docs: generated $generated pages in $DocsDir"
}

Run-Sync
