#!/usr/bin/env pwsh
# seed_project.ps1 -- project commands behind the installed `seed` dispatcher.
#
# Windows/PowerShell twin of tools/seed_project.sh. It supports local path
# dependencies (the current packaging boundary), content-addressed project
# builds and the same user-facing commands:
#
#   seed new NAME [DIR]
#   seed init [DIR]
#   seed check [PROJECT]
#   seed build [PROJECT]
#   seed run [PROJECT] [-- ARG...]
#   seed test [PROJECT]
#   seed pkg resolve|install|verify [PROJECT]
#
# `pkg install` validates the lock and local dependency trees. The Windows path
# stages those trees directly; it does not require a content-addressed store.

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Windows PowerShell 5.1 has no $IsWindows; PowerShell 7 sets it. Define the
# same switch so one script runs under both.
if (-not (Test-Path variable:IsWindows)) {
    $IsWindows = ($env:OS -eq 'Windows_NT') -or
        ([System.Environment]::OSVersion.Platform -eq 'Win32NT')
}

$ProjectScriptRoot = $PSScriptRoot
function Get-SeedRun {
    # Installed layout: seed_run.exe next to this script (lib/seed).
    # Repo layout: .build/seed_run.exe (make seed-tools / seedbuild).
    $candidates = @(
        (Join-Path $ProjectScriptRoot 'seed_run.exe'),
        (Join-Path $ProjectScriptRoot '../.build/seed_run.exe')
    )
    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath $candidate -PathType Leaf) { return $candidate }
    }
    [Console]::Error.WriteLine('seed: seed_run.exe not found (build the tools first)')
    exit 1
}
$UnitsHelper = if ($env:SEED_UNITS_SD) {
    $env:SEED_UNITS_SD
} else {
    $candidates = @(
        (Join-Path $ProjectScriptRoot 'seed_units.sd'),
        (Join-Path $ProjectScriptRoot 'seed/seed_units.sd')
    )
    $found = $null
    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath $candidate -PathType Leaf) { $found = $candidate; break }
    }
    $found
}
$Seed0 = if ($env:SEED0_BIN) {
    $env:SEED0_BIN
} else {
    $candidates = @(
        (Join-Path $ProjectScriptRoot 'seed0.exe'),
        (Join-Path $ProjectScriptRoot '..\bootstrap\seed0.exe'),
        (Join-Path $ProjectScriptRoot '..\bootstrap\seed0')
    )
    $found = $null
    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath $candidate -PathType Leaf) { $found = $candidate; break }
    }
    $found
}

function Get-SeedUnits {
    param(
        [Parameter(Mandatory = $true)][string]$Directory,
        [Parameter(Mandatory = $true)][string]$Main
    )
    if ([string]::IsNullOrWhiteSpace($Seed0)) {
        throw 'seed_units: the stage-0 interpreter is not available'
    }
    if ([string]::IsNullOrWhiteSpace($UnitsHelper) -or
        -not (Test-Path -LiteralPath $UnitsHelper -PathType Leaf)) {
        throw "seed_units: helper not found: $UnitsHelper"
    }
    $lines = @(& $Seed0 $UnitsHelper -- $Directory $Main)
    if ($LASTEXITCODE -ne 0) {
        throw 'seed_units: import closure failed'
    }
    return $lines
}

$Seedc = if ($env:SEEDC_BIN) {
    $env:SEEDC_BIN
} else {
    $candidate = Join-Path $ProjectScriptRoot '..\compiler\seedc.exe'
    if (Test-Path -LiteralPath $candidate -PathType Leaf) { $candidate } else { Join-Path $ProjectScriptRoot '..\compiler\seedc-native' }
}

$BuildCache = if ($env:SEED_PROJECT_CACHE) {
    $env:SEED_PROJECT_CACHE
} elseif ($IsWindows) {
    $base = if ($env:LOCALAPPDATA) { $env:LOCALAPPDATA } else { $env:USERPROFILE }
    Join-Path $base 'seed/projects'
} else {
    $base = if ($env:XDG_CACHE_HOME) { $env:XDG_CACHE_HOME } else { Join-Path $HOME '.cache' }
    Join-Path $base 'seed/projects'
}

$MaxProjectSources = 512
$MaxProjectBytes = 32MB

function Fail {
    param([Parameter(Mandatory = $true)][string]$Message)
    [Console]::Error.WriteLine("seed: $Message")
    exit 1
}

function Write-Usage {
    param([int]$Status = 2)
    $text = @'
usage:
  seed new NAME [DIR]
  seed init [DIR]
  seed check [PROJECT]
  seed build [PROJECT]
  seed run [PROJECT] [-- ARG...]
  seed run FILE.sd [--] [ARG...]
  seed test [PROJECT]
  seed doc [PROJECT] [--out DIR] [--check] [--strict] [--private] [--open]
  seed pkg resolve|install|verify [PROJECT]
  seed cache stat|clean [--all]

Projects use src/main.sd, tests/*.sd, seed.toml and seed.lock. A FILE.sd runs
through the compiled-script cache under SEED_BIN (default %LOCALAPPDATA%\Seed\bin).
'@
    [Console]::Error.WriteLine($text)
    exit $Status
}

function Assert-Compiler {
    if (-not (Test-Path -LiteralPath $Seedc -PathType Leaf)) {
        Fail "compiler not found: $Seedc"
    }
}

function Get-FileSha256 {
    param([Parameter(Mandatory = $true)][string]$Path)
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Get-TextSha256 {
    param([Parameter(Mandatory = $true)][string]$Text)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $bytes = $sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($Text))
        return ([System.BitConverter]::ToString($bytes) -replace '-', '').ToLowerInvariant()
    } finally {
        $sha.Dispose()
    }
}

function New-TempDirectory {
    $path = Join-Path ([System.IO.Path]::GetTempPath()) ('seed-project-' + [guid]::NewGuid().ToString('N'))
    [void][System.IO.Directory]::CreateDirectory($path)
    return $path
}

function Invoke-Process {
    param(
        [Parameter(Mandatory = $true)][string]$File,
        [string[]]$Arguments = @(),
        [string]$WorkingDirectory = (Get-Location).Path,
        [int]$TimeoutSeconds = 0
    )

    $psi = [System.Diagnostics.ProcessStartInfo]::new()
    $psi.FileName = $File
    foreach ($argument in $Arguments) { $psi.ArgumentList.Add($argument) }
    $psi.WorkingDirectory = $WorkingDirectory
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true

    $process = [System.Diagnostics.Process]::Start($psi)
    $stdoutTask = $process.StandardOutput.ReadToEndAsync()
    $stderrTask = $process.StandardError.ReadToEndAsync()
    if ($TimeoutSeconds -gt 0) {
        if (-not $process.WaitForExit($TimeoutSeconds * 1000)) {
            try { $process.Kill($true) } catch { }
            [void]$process.WaitForExit(5000)
            return [pscustomobject]@{
                ExitCode = 124
                Stdout = $stdoutTask.Result
                Stderr = $stderrTask.Result + "`ntimed out after $TimeoutSeconds s"
            }
        }
    } else {
        $process.WaitForExit()
    }
    return [pscustomobject]@{
        ExitCode = $process.ExitCode
        Stdout = $stdoutTask.Result
        Stderr = $stderrTask.Result
    }
}

function Test-PackageName {
    param([string]$Name)
    return ($Name -match '^[a-z][a-z0-9_]*$')
}

function ConvertTo-RelativeDependencyPath {
    param([Parameter(Mandatory = $true)][string]$Path)

    if ($Path -match '^[\\/]' -or $Path -match '^[A-Za-z]:') {
        throw "absolute path is not allowed: $Path"
    }
    $parts = $Path -split '[\\/]'
    $stack = [System.Collections.Generic.List[string]]::new()
    foreach ($part in $parts) {
        if ([string]::IsNullOrEmpty($part) -or $part -eq '.') { continue }
        if ($part -eq '..') {
            if ($stack.Count -eq 0) { throw "path escapes the project: $Path" }
            $stack.RemoveAt($stack.Count - 1)
            continue
        }
        $stack.Add($part)
    }
    if ($stack.Count -eq 0) { throw "invalid empty dependency path: $Path" }
    return ($stack -join '/')
}

function Read-Toml {
    param([Parameter(Mandatory = $true)][string]$Path)

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        Fail "no seed.toml at $Path"
    }
    $package = [ordered]@{
        Name = $null
        Version = $null
        Kind = 'bin'
        Icon = ''
    }
    $dependencies = [ordered]@{}
    $section = ''
    foreach ($raw in [System.IO.File]::ReadLines($Path)) {
        $line = $raw
        if ($line.TrimStart().StartsWith('#')) { continue }
        if ($line -match '\s+#') { $line = $line.Substring(0, $line.IndexOf('#')) }
        $line = $line.Trim()
        if ($line -eq '') { continue }
        if ($line -match '^\[(.+)\]$') {
            $section = $Matches[1].Trim()
            continue
        }
        if ($line -notmatch '^([A-Za-z0-9_]+)\s*=\s*"(.*)"\s*$') {
            Fail "invalid line in $Path`: $raw"
        }
        $key = $Matches[1]
        $value = $Matches[2]
        switch ($section) {
            'package' {
                if ($key -eq 'name') { $package.Name = $value }
                elseif ($key -eq 'version') { $package.Version = $value }
                elseif ($key -eq 'kind') { $package.Kind = $value }
                elseif ($key -eq 'icon') { $package.Icon = $value }
            }
            'dependencies' {
                $dependencies[$key] = $value
            }
        }
    }
    if (-not (Test-PackageName $package.Name)) {
        Fail "seed.toml has no valid [package].name"
    }
    if ($package.Version -notmatch '^[0-9]+\.[0-9]+\.[0-9]+$') {
        Fail "seed.toml has no valid [package].version"
    }
    if ($package.Kind -notin @('bin', 'lib')) {
        Fail "seed.toml has an invalid [package].kind: $($package.Kind)"
    }
    return [pscustomobject]@{
        Name = $package.Name
        Version = $package.Version
        Kind = $package.Kind
        Icon = $package.Icon
        Dependencies = $dependencies
    }
}

function Get-DependencyFiles {
    param([Parameter(Mandatory = $true)][string]$Directory)

    $root = [System.IO.Path]::GetFullPath($Directory)
    $files = [ordered]@{}
    foreach ($file in (Get-ChildItem -LiteralPath $root -Recurse -File -Filter '*.sd' | Sort-Object FullName)) {
        if ($file.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
            throw "symlink in dependency: $($file.FullName)"
        }
        $relative = $file.FullName.Substring($root.Length).TrimStart('\', '/') -replace '\\', '/'
        $files[$relative] = Get-FileSha256 -Path $file.FullName
    }
    return $files
}

function Write-ProjectLock {
    param(
        [Parameter(Mandatory = $true)][string]$Project,
        [Parameter(Mandatory = $true)]$Toml
    )

    $dependencies = [ordered]@{}
    foreach ($name in ($Toml.Dependencies.Keys | Sort-Object)) {
        $path = ConvertTo-RelativeDependencyPath -Path $Toml.Dependencies[$name]
        $full = Join-Path $Project $path
        if (-not (Test-Path -LiteralPath $full -PathType Container)) {
            Fail "dependency directory not found: $name -> $path"
        }
        $dependencies[$name] = [ordered]@{
            files = Get-DependencyFiles -Directory $full
            path = $path
            version = ''
        }
    }
    $lock = [ordered]@{
        dependencies = $dependencies
        package = [ordered]@{
            name = $Toml.Name
            version = $Toml.Version
        }
    }
    $json = ConvertTo-Json -InputObject $lock -Depth 10
    [System.IO.File]::WriteAllText((Join-Path $Project 'seed.lock'), $json + "`n")
}

function Read-ProjectLock {
    param([Parameter(Mandatory = $true)][string]$Project)

    $path = Join-Path $Project 'seed.lock'
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        Fail "seed.lock is missing; run 'seed pkg resolve' first"
    }
    try {
        return (Get-Content -LiteralPath $path -Raw | ConvertFrom-Json)
    } catch {
        Fail "seed.lock is not valid JSON: $($_.Exception.Message)"
    }
}

function Assert-ProjectLock {
    param(
        [Parameter(Mandatory = $true)][string]$Project,
        [Parameter(Mandatory = $true)]$Toml,
        [Parameter(Mandatory = $true)]$Lock
    )

    if ($Lock.package.name -ne $Toml.Name -or $Lock.package.version -ne $Toml.Version) {
        Fail 'manifest package differs from seed.lock; run ''seed pkg resolve'''
    }
    $lockNames = @($Lock.dependencies.PSObject.Properties | ForEach-Object { $_.Name } | Sort-Object)
    $tomlNames = @($Toml.Dependencies.Keys | Sort-Object)
    if (($lockNames -join ',') -ne ($tomlNames -join ',')) {
        Fail 'manifest or dependencies differ from seed.lock; run ''seed pkg resolve'''
    }
    foreach ($name in $tomlNames) {
        $entry = $Lock.dependencies.$name
        $path = ConvertTo-RelativeDependencyPath -Path $Toml.Dependencies[$name]
        if ($entry.path -ne $path) {
            Fail "lock path differs for $name; run 'seed pkg resolve'"
        }
        $full = Join-Path $Project $path
        if (-not (Test-Path -LiteralPath $full -PathType Container)) {
            Fail "locked dependency is missing: $name"
        }
        $current = Get-DependencyFiles -Directory $full
        $locked = $entry.files
        $lockedNames = @($locked.PSObject.Properties | ForEach-Object { $_.Name } | Sort-Object)
        $currentNames = @($current.Keys | Sort-Object)
        if (($lockedNames -join ',') -ne ($currentNames -join ',')) {
            Fail "locked dependency files differ for $name; run 'seed pkg resolve'"
        }
        foreach ($file in $currentNames) {
            if ($locked.$file -ne $current[$file]) {
                Fail "locked dependency file changed: $name/$file; run 'seed pkg resolve'"
            }
        }
    }
}

function Find-Project {
    param([string]$Candidate = '.')

    if (-not (Test-Path -LiteralPath $Candidate -PathType Container)) {
        Fail "project directory not found: $Candidate"
    }
    $current = [System.IO.Path]::GetFullPath($Candidate)
    while ($current) {
        if (Test-Path -LiteralPath (Join-Path $current 'seed.toml') -PathType Leaf) {
            return $current
        }
        $parent = [System.IO.Path]::GetDirectoryName($current)
        if ($parent -eq $current -or [string]::IsNullOrEmpty($parent)) { break }
        $current = $parent
    }
    Fail "no seed.toml found from $Candidate; run 'seed init' or pass a project directory"
}

function Get-ProjectNameFromDirectory {
    param([Parameter(Mandatory = $true)][string]$Directory)

    $name = Split-Path -Leaf ([System.IO.Path]::GetFullPath($Directory))
    $name = $name.ToLowerInvariant() -replace '[^a-z0-9_]', '_'
    if (-not (Test-PackageName $name)) {
        Fail 'project directory must yield a package name [a-z][a-z0-9_]*; pass a valid name explicitly'
    }
    return $name
}

function Write-ProjectDocument {
    param(
        [Parameter(Mandatory = $true)][string]$Directory,
        [Parameter(Mandatory = $true)][string]$Relative,
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][string]$Text
    )
    $path = Join-Path $Directory $Relative
    $parent = Split-Path -Parent $path
    if ($parent -and -not (Test-Path -LiteralPath $parent)) {
        [void][System.IO.Directory]::CreateDirectory($parent)
    }
    $body = $Text.Replace('{{PROJECT_NAME}}', $Name).TrimEnd() + "`n"
    [System.IO.File]::WriteAllText($path, $body)
}

function New-ProjectFiles {
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][string]$Directory,
        [switch]$AllowExisting
    )

    if (-not (Test-PackageName $Name)) {
        Fail "invalid package name '$Name' (use lowercase letters, digits and underscores)"
    }
    if ((Test-Path -LiteralPath $Directory) -and -not $AllowExisting) {
        Fail "destination already exists: $Directory"
    }
    foreach ($existing in @('seed.toml', 'seed.lock', 'src/main.sd', 'tests/smoke.sd',
                            'AGENTS.md', 'README.md', 'docs/PRD.md', 'docs/SPECS.md',
                            'docs/ROADMAP.md', 'docs/CHANGELOG.md', 'docs/DECISIONS.md',
                            'docs/RELEASE.md', 'docs/DOCS.md')) {
        if (Test-Path -LiteralPath (Join-Path $Directory $existing)) {
            Fail "$Directory/$existing already exists"
        }
    }
    [void][System.IO.Directory]::CreateDirectory($Directory)
    [void][System.IO.Directory]::CreateDirectory((Join-Path $Directory 'src'))
    [void][System.IO.Directory]::CreateDirectory((Join-Path $Directory 'tests'))

    $toml = @"
[package]
name = "$Name"
version = "0.1.0"

[dependencies]
"@
    [System.IO.File]::WriteAllText((Join-Path $Directory 'seed.toml'), $toml + "`n")
    [System.IO.File]::WriteAllText((Join-Path $Directory 'src/main.sd'), "//! Project entry point.`nfn main() {`n  print(`"hello from Seed`");`n}`n")
    [System.IO.File]::WriteAllText((Join-Path $Directory 'tests/smoke.sd'), "fn main() {`n  print(`"smoke test passed`");`n}`n")

    Write-ProjectDocument -Directory $Directory -Name $Name -Relative 'AGENTS.md' -Text @'
# AGENTS.md

This is the entry point for AI agents and LLMs working on this project.
Read it before changing code.

## 1. Language and libraries

This project is written in **Seed**.

- Seed language and compiler: <https://github.com/aerunti/seed-lang>
  - `docs/LANGUAGE.md` is the language contract.
  - `docs/TESTING.md` explains project tests, case tests and TAP output.
  - `BUILDING.md` explains the toolchain.
- Seed libraries: <https://github.com/aerunti/seed-libs>
  - `catalog.json` lists the packages; each package has `src/` and `tests/`.
- If the sibling checkouts exist, read them directly: `../seed-lang/docs/`
  and `../seed-libs/`. Declare dependencies in `seed.toml`, then run
  `seed pkg resolve` and `seed pkg install` before using them.

## 2. Project documents

Keep these current; they are part of the deliverable, not optional notes.

- `README.md` — what the project is, quickstart, layout.
- `docs/PRD.md` — product requirements: problem, users, goals, metrics.
- `docs/SPECS.md` — technical specification: architecture, interfaces, errors.
- `docs/ROADMAP.md` — now / next / later and version targets.
- `docs/CHANGELOG.md` — user-visible changes, Keep a Changelog style.
- `docs/DECISIONS.md` — architecture decision records (append-only).
- `docs/DOCS.md` — code documentation standard and `seed doc` usage.
- `docs/RELEASE.md` — the pre-tag checklist.

## 3. Before every commit

1. Add or update **unit tests** and **e2e tests** for the change.
2. Run `seed check`, `seed build` and `seed test`; run the e2e suite. All
   must pass. Do not commit red tests.
3. Update the documentation affected by the change: README, SPECS, PRD,
   ROADMAP, CHANGELOG, DECISIONS and this file when the workflow changes.
   Run `seed doc --check` after changing code docs or guides.
4. Keep `seed.lock` in the commit. Never commit build artifacts, caches,
   generated binaries, secrets or local scratch files.
5. One logical change per commit, with the *why* in the message.

## 4. Tags and releases

Never create a tag unless all of these are true:

- the tree is clean and `seed test` plus the e2e suite are green;
- `seed doc --check --strict` passes;
- `docs/CHANGELOG.md` has a dated section for the version;
- the version in `seed.toml` matches the tag;
- README, SPECS, PRD, ROADMAP and AGENTS are current;
- `docs/RELEASE.md` is complete;
- security, compatibility and migration notes are handled.

Tag a reviewed commit, never a dirty tree. Prefer a signed tag.

## 5. PRD rule

If `docs/PRD.md` is still a stub, ask the user for the product goals, users,
constraints and success metrics. If the user asks you to proceed, generate a
draft from the project structure, mark it `DRAFT - needs review`, and list the
open questions. Never present guesses as facts.

## 6. Style

- Small, direct functions; comments explain why, not what.
- Errors are explicit (`Result`/`Option`); resources are scope-owned.
- Tests are deterministic: no network, no clock, no ordering assumptions.
'@

    Write-ProjectDocument -Directory $Directory -Name $Name -Relative 'README.md' -Text @'
# {{PROJECT_NAME}}

> Status: early development.

{{PROJECT_NAME}} is a Seed project. Replace this paragraph with the product
summary; the source of truth is [docs/PRD.md](docs/PRD.md).

## Quickstart

```sh
seed check
seed build
seed run
seed test
```

`seed check` type-checks, `seed build` publishes `build/<package>`,
`seed run` executes it, and `seed test` runs `tests/*.sd` and `tests/<case>/`.

## Layout

```
seed.toml        package name, version and dependencies
seed.lock        resolved dependency lock (commit it)
src/main.sd      program entry point
tests/           unit tests (simple files) and case tests
docs/            PRD, specs, roadmap, changelog, decisions, release checklist
```

## Documentation

- [docs/PRD.md](docs/PRD.md) — product requirements
- [docs/SPECS.md](docs/SPECS.md) — technical specification
- [docs/ROADMAP.md](docs/ROADMAP.md) — roadmap and milestones
- [docs/CHANGELOG.md](docs/CHANGELOG.md) — changes by version
- [docs/DECISIONS.md](docs/DECISIONS.md) — architecture decisions
- [docs/DOCS.md](docs/DOCS.md) — code documentation standard
- [docs/RELEASE.md](docs/RELEASE.md) — pre-tag checklist

Agents must read [AGENTS.md](AGENTS.md) first.

## Tests

```sh
seed test
```

Add a `tests/<name>.sd` file for a simple test (exit 0 passes) or a
`tests/<name>/` directory with `test.sd`, `args`, `mode` and `expected.*` for
a case test. See the Seed `docs/TESTING.md`.

## License

Add a license before distributing this project.
'@

    Write-ProjectDocument -Directory $Directory -Name $Name -Relative 'docs/DOCS.md' -Text @'
# Documentation standard

## Code comments

- `///` documents the next top-level item: `fn`, `struct`, `enum`, `resource`,
  `const` or `let`.
- `//!` documents the module and goes at the top of the file.
- Markdown is allowed inside both.
- Document every `pub` item, every struct field and every enum variant.

### Required sections

| Item | Sections |
|---|---|
| function with parameters | `# Arguments` |
| function with a non-void return | `# Returns` |
| function returning `Result`/`Option` | `# Errors` |
| `unsafe fn` | `# Safety` |
| resource, or move/ownership that is not obvious | `# Ownership` |
| non-trivial algorithm | `# Complexity` |
| deprecated item | `@deprecated X.Y.Z: name the replacement` |

### Links and examples

Link API items by name in square brackets and backticks:

```text
[`add`] [`Point`] [`module::add`]
```

Link guides with normal Markdown: `[the PRD](../docs/PRD.md)`.
- Examples use a fenced `sd` block and must be real code, not pseudocode.

```sd
/// Adds two integers.
pub fn add(a: int, b: int) -> int {
  return a + b;
}
```

## Generate the site

```sh
seed doc                  # writes build/doc
seed doc --check          # validates docs, sections, links and guides
seed doc --check --strict # warnings are errors; use before a tag
seed doc --out docs/html  # publish the generated site
seed doc --open           # generate and open index.html
```

`seed doc` compiles `tools/seed_doc.sd` on demand with the Seed toolchain; the
output is deterministic and works offline.

## Output

```
build/doc/index.html          landing: summary, guides, API index, search
build/doc/api/<module>.html   items with stable anchors (#fn-add, #struct-Point)
build/doc/guide/<name>.html   rendered Markdown guides
build/doc/search-index.json   client-side search data
build/doc/static/doc.css|js   offline assets
```

`docs/html/` is a generated artifact. Publish it from CI or a release job; do
not edit it by hand. Commit it only for a release, with the generated banner.

## Rules

- API facts live in `///`; product/why/roadmap live in the `.md` guides.
- Do not duplicate signatures in `SPECS.md`; link to the generated API.
- Run `seed doc --check` before every commit that changes code docs or guides.
- Run `seed doc --check --strict` before creating a tag.
'@

    Write-ProjectDocument -Directory $Directory -Name $Name -Relative 'docs/PRD.md' -Text @'
# Product Requirements Document (PRD)

> **Status: DRAFT - needs review.** This file was created by `seed new` as a
> prompt, not as a finished PRD. Agents must ask the user for the missing
> product decisions. If the user asks for a draft, derive it from the project
> structure, mark assumptions explicitly and list open questions.

## 1. Problem

What problem does this project solve, for whom, and why now?

## 2. Goals

- ...

## 3. Non-goals

- ...

## 4. Users and personas

| User | Need | Evidence |
|---|---|---|
|  |  |  |

## 5. Use cases

1. ...
2. ...

## 6. Functional requirements

| ID | Requirement | Priority |
|---|---|---|
| FR-1 |  | must |

## 7. Non-functional requirements

- Performance:
- Security and privacy:
- Compatibility:
- Operability:

## 8. Success metrics

How will we know it worked? Prefer measurable outcomes.

## 9. Constraints and assumptions

- ...

## 10. Open questions

- [ ] ...
'@

    Write-ProjectDocument -Directory $Directory -Name $Name -Relative 'docs/SPECS.md' -Text @'
# Technical Specification

Link the product goals in [PRD.md](PRD.md). This document describes *how* the
project works and must be updated before a tag.

## 1. Overview

What the system does and the main components.

## 2. Architecture

Modules, data flow and boundaries. Record non-obvious choices in
[DECISIONS.md](DECISIONS.md).

## 3. Data model

Types, invariants, ownership and lifecycle.

## 4. Interfaces

Public functions, commands, file formats, protocols or APIs. Include error
codes and compatibility notes.

## 5. Error handling

What is recoverable (`Result`/`Option`) and what is fatal. What does the user
see?

## 6. Security

Trust boundaries, untrusted input, secrets, resource limits and failure modes.

## 7. Performance

Budgets, expected load, benchmarks and known limits.

## 8. Compatibility and migration

Versioning rules, deprecations and data/schema migrations.

## 9. Test strategy

Unit and e2e coverage, fixtures, determinism and the commands that must pass.

## 10. Open questions

- [ ] ...
'@

    Write-ProjectDocument -Directory $Directory -Name $Name -Relative 'docs/ROADMAP.md' -Text @'
# Roadmap

The roadmap is directional; the PRD defines the problem and the specs define
the current contract.

## Now

- [ ] v0.1: project skeleton, first usable path.

## Next

- [ ] ...

## Later

- [ ] ...

## Milestones

| Version | Scope | Status |
|---|---|---|
| 0.1.0 | Initial skeleton | in progress |

## Risks

- ...
'@

    Write-ProjectDocument -Directory $Directory -Name $Name -Relative 'docs/CHANGELOG.md' -Text @'
# Changelog

All notable changes to this project are recorded here.
The format is based on [Keep a Changelog](https://keepachangelog.com/) and
this project follows [Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added

- Initial Seed project skeleton created by `seed new`.

### Changed

- ...

### Fixed

- ...

## Release process

Before tagging, move the `Unreleased` entries into a dated
`## [X.Y.Z] - YYYY-MM-DD` section, bump `seed.toml`, and complete
[RELEASE.md](RELEASE.md). Never tag with an empty or stale changelog.
'@

    Write-ProjectDocument -Directory $Directory -Name $Name -Relative 'docs/DECISIONS.md' -Text @'
# Decisions (ADRs)

Append one entry per decision. Do not rewrite history; supersede an entry with
a new one and link both.

## ADR-0001: Use Seed for this project

- Date: YYYY-MM-DD
- Status: accepted
- Context: ...
- Decision: ...
- Consequences: ...

## Template

```
## ADR-NNNN: Title

- Date:
- Status: proposed | accepted | superseded by ADR-NNNN
- Context: what forces are at play?
- Decision: what we will do.
- Consequences: what becomes easier or harder, and what we accept.
```
'@

    Write-ProjectDocument -Directory $Directory -Name $Name -Relative 'docs/RELEASE.md' -Text @'
# Release checklist

A tag is a promise. Do not create one until every item below is true.

## 1. Code and tests

- [ ] `seed check` passes.
- [ ] `seed build` produces the artifact from a clean tree.
- [ ] `seed test` passes (unit and case tests).
- [ ] The e2e suite passes; record the command and the result.
- [ ] No skipped tests or known-gap cases that affect the release.
- [ ] `seed.lock` is committed and resolves from a clean checkout.

## 2. Documentation

- [ ] `README.md` matches the behavior.
- [ ] `docs/PRD.md` goals and metrics are current.
- [ ] `docs/SPECS.md` interfaces, errors and compatibility are current.
- [ ] `docs/ROADMAP.md` marks what shipped.
- [ ] `docs/CHANGELOG.md` has a dated `[X.Y.Z]` section.
- [ ] `docs/DECISIONS.md` records decisions made since the last tag.
- [ ] `seed doc --check --strict` passes for code docs and guides.
- [ ] `AGENTS.md` workflow still matches the repository.

## 3. Version and compatibility

- [ ] `seed.toml` version equals the tag (`vX.Y.Z`).
- [ ] Breaking changes are documented with a migration path.
- [ ] Deprecations have a removal version.
- [ ] API/schema/format changes have compatibility notes.

## 4. Security and supply chain

- [ ] No secrets or credentials in the tree or history.
- [ ] Dependencies reviewed; lockfile updated intentionally.
- [ ] Threat model/security notes updated if the surface changed.

## 5. Release

- [ ] Tag created from a reviewed, clean commit (prefer signed).
- [ ] Release notes generated from the changelog.
- [ ] Artifacts/checksums published where applicable.
- [ ] Rollback plan and owner documented.

## 6. After the tag

- [ ] Post-release smoke check.
- [ ] Close the milestone and update the roadmap.
- [ ] Open the next `Unreleased` section.
'@

    $lock = [ordered]@{
        dependencies = [ordered]@{}
        package = [ordered]@{
            name = $Name
            version = '0.1.0'
        }
    }
    $json = ConvertTo-Json -InputObject $lock -Depth 10
    [System.IO.File]::WriteAllText((Join-Path $Directory 'seed.lock'), $json + "`n")
}

function New-Snapshot {
    param(
        [Parameter(Mandatory = $true)][string]$Project,
        [Parameter(Mandatory = $true)][string]$Entry,
        [Parameter(Mandatory = $true)]$Lock
    )

    $temp = New-TempDirectory
    $snapshot = Join-Path $temp 'snapshot'
    [void][System.IO.Directory]::CreateDirectory($snapshot)

    $sourceSubdir = Split-Path -Parent $Entry
    if ($sourceSubdir -eq '.') { $sourceSubdir = '' }
    $sourceRoot = if ($sourceSubdir) { Join-Path $Project $sourceSubdir } else { $Project }
    $units = @(Get-SeedUnits -Directory $sourceRoot -Main (Split-Path -Leaf $Entry))
    $count = 0
    [long]$total = 0
    foreach ($unit in $units) {
        $source = Join-Path $sourceRoot $unit
        $size = (Get-Item -LiteralPath $source).Length
        $count++
        $total += $size
        if ($count -gt $MaxProjectSources) { Fail "project exceeds $MaxProjectSources source files" }
        if ($total -gt $MaxProjectBytes) { Fail "project exceeds $MaxProjectBytes source bytes" }
        $relative = if ($sourceSubdir) { "$sourceSubdir/$unit" } else { $unit }
        $target = Join-Path $snapshot $relative
        $parent = Split-Path -Parent $target
        if ($parent) { [void][System.IO.Directory]::CreateDirectory($parent) }
        Copy-Item -LiteralPath $source -Destination $target -Force
    }

    foreach ($property in $Lock.dependencies.PSObject.Properties) {
        $name = $property.Name
        $rel = $Lock.dependencies.$name.path
        $source = Join-Path $Project $rel
        $dest = [System.IO.Path]::GetFullPath((Join-Path $snapshot $rel))
        if (-not $dest.StartsWith($temp, [System.StringComparison]::OrdinalIgnoreCase)) {
            Fail "dependency snapshot escapes the build directory: $rel"
        }
        [void][System.IO.Directory]::CreateDirectory($dest)
        Copy-Item -Path (Join-Path $source '*') -Destination $dest -Recurse -Force
    }

    return [pscustomobject]@{
        Temp = $temp
        Path = $snapshot
        Entry = if ($sourceSubdir) { "$sourceSubdir/$(Split-Path -Leaf $Entry)" } else { $Entry }
    }
}

function Get-SnapshotKey {
    param(
        [Parameter(Mandatory = $true)][string]$Snapshot,
        [Parameter(Mandatory = $true)][string]$Entry,
        [Parameter(Mandatory = $true)][string]$LockPath,
        [string]$Salt = ''
    )

    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add('seed-project-build-v1')
    $lines.Add("compiler $(Get-FileSha256 -Path $Seedc)")
    $lines.Add("lock $(Get-FileSha256 -Path $LockPath)")
    $lines.Add("entry $Entry")
    if ($Salt) { $lines.Add("salt $Salt") }
    foreach ($file in (Get-ChildItem -LiteralPath $Snapshot -Recurse -File | Sort-Object FullName)) {
        $relative = $file.FullName.Substring($Snapshot.Length).TrimStart('\', '/') -replace '\\', '/'
        $lines.Add("$relative $($file.Length) $(Get-FileSha256 -Path $file.FullName)")
    }
    return Get-TextSha256 -Text ($lines -join "`n")
}

function Get-CacheArtifact {
    param(
        [Parameter(Mandatory = $true)][string]$Key,
        [Parameter(Mandatory = $true)][string]$Output
    )

    $entry = Join-Path $BuildCache "$Key.bin"
    $meta = Join-Path $BuildCache "$Key.sha256"
    if (-not (Test-Path -LiteralPath $entry -PathType Leaf) -or -not (Test-Path -LiteralPath $meta -PathType Leaf)) {
        return $false
    }
    $expected = ([System.IO.File]::ReadAllText($meta)).Trim().ToLowerInvariant()
    if ($expected -notmatch '^[0-9a-f]{64}$') { return $false }
    if ((Get-FileSha256 -Path $entry) -ne $expected) { return $false }
    $parent = Split-Path -Parent $Output
    if ($parent) { [void][System.IO.Directory]::CreateDirectory($parent) }
    Copy-Item -LiteralPath $entry -Destination $Output -Force
    return $true
}

function Set-CacheArtifact {
    param(
        [Parameter(Mandatory = $true)][string]$Key,
        [Parameter(Mandatory = $true)][string]$Source
    )

    [void][System.IO.Directory]::CreateDirectory($BuildCache)
    $entry = Join-Path $BuildCache "$Key.bin"
    $meta = Join-Path $BuildCache "$Key.sha256"
    $entryTemp = Join-Path $BuildCache ".$Key.bin.$PID.tmp"
    $metaTemp = Join-Path $BuildCache ".$Key.sha256.$PID.tmp"
    Copy-Item -LiteralPath $Source -Destination $entryTemp -Force
    [System.IO.File]::WriteAllText($metaTemp, (Get-FileSha256 -Path $entryTemp) + "`n")
    Move-Item -LiteralPath $entryTemp -Destination $entry -Force
    Move-Item -LiteralPath $metaTemp -Destination $meta -Force
}

function Compile-Entry {
    param(
        [Parameter(Mandatory = $true)][string]$Source,
        [Parameter(Mandatory = $true)][string]$Output,
        [string[]]$Extra = @()
    )

    $arguments = @($Source, $Output)
    if ($IsWindows) { $arguments += 'windows' }
    $arguments += $Extra
    return Invoke-Process -File $Seedc -Arguments $arguments -WorkingDirectory (Split-Path -Parent $Source)
}

function Build-ProjectEntry {
    param(
        [Parameter(Mandatory = $true)][string]$Project,
        [Parameter(Mandatory = $true)][string]$Entry,
        [Parameter(Mandatory = $true)][string]$Output,
        [Parameter(Mandatory = $true)]$Lock,
        [string[]]$Extra = @(),
        [string]$Salt = ''
    )

    $snapshot = New-Snapshot -Project $Project -Entry $Entry -Lock $Lock
    try {
        $key = Get-SnapshotKey -Snapshot $snapshot.Path -Entry $snapshot.Entry -LockPath (Join-Path $Project 'seed.lock') -Salt $Salt
        if (Get-CacheArtifact -Key $key -Output $Output) {
            if (-not $IsWindows) { & chmod 755 $Output 2>$null }
            Write-Host "seed: build cache hit ($($key.Substring(0, 12)))"
            return
        }
        $artifact = Join-Path $snapshot.Path '.seed-artifact'
        $entryPath = Join-Path $snapshot.Path $snapshot.Entry
        $result = Compile-Entry -Source $entryPath -Output $artifact -Extra $Extra
        if ($result.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $artifact -PathType Leaf)) {
            Fail "build failed: $Entry`n$($result.Stderr)"
        }
        Set-CacheArtifact -Key $key -Source $artifact
        $parent = Split-Path -Parent $Output
        if ($parent) { [void][System.IO.Directory]::CreateDirectory($parent) }
        Copy-Item -LiteralPath $artifact -Destination $Output -Force
        if (-not $IsWindows) { & chmod 755 $Output 2>$null }
        Write-Host "seed: build cache miss ($($key.Substring(0, 12)))"
    } finally {
        if (Test-Path -LiteralPath $snapshot.Temp) {
            Remove-Item -LiteralPath $snapshot.Temp -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

function Check-ProjectEntry {
    param(
        [Parameter(Mandatory = $true)][string]$Project,
        [Parameter(Mandatory = $true)][string]$Entry,
        [Parameter(Mandatory = $true)]$Lock
    )

    $snapshot = New-Snapshot -Project $Project -Entry $Entry -Lock $Lock
    try {
        $entryPath = Join-Path $snapshot.Path $snapshot.Entry
        $result = Invoke-Process -File $Seedc -Arguments @('--check', $entryPath) -WorkingDirectory (Split-Path -Parent $entryPath)
        if ($result.ExitCode -ne 0) {
            Fail "check failed: $Entry`n$($result.Stderr)"
        }
    } finally {
        if (Test-Path -LiteralPath $snapshot.Temp) {
            Remove-Item -LiteralPath $snapshot.Temp -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
    Write-Host "seed: check ok ($Entry)"
}

function Get-ProjectOutput {
    param(
        [Parameter(Mandatory = $true)][string]$Project,
        [Parameter(Mandatory = $true)][string]$Name
    )

    $leaf = if ($IsWindows) { "$Name.exe" } else { $Name }
    return (Join-Path $Project "build/$leaf")
}

function Invoke-ProjectCommand {
    param(
        [Parameter(Mandatory = $true)][string]$Command,
        [string[]]$Arguments = @()
    )

    # `seed run FILE.sd [args...]` is script mode, not a project. `--` is an
    # optional separator so a leading dash can be forwarded to the script.
    if ($Command -eq 'run' -and $Arguments.Count -ge 1 -and
        $Arguments[0] -match '\.sd$' -and
        (Test-Path -LiteralPath $Arguments[0] -PathType Leaf)) {
        $scriptArgs = @()
        if ($Arguments.Count -gt 1) {
            $scriptArgs = @($Arguments | Select-Object -Skip 1)
            if ($scriptArgs.Count -gt 0 -and $scriptArgs[0] -eq '--') {
                $scriptArgs = @($scriptArgs | Select-Object -Skip 1)
            }
        }
        $runner = Get-SeedRun
        $all = @($Arguments[0]) + $scriptArgs
        & $runner @all
        exit $LASTEXITCODE
    }

    $projectArgument = $null
    $runArguments = @()
    $docArguments = @()
    switch ($Command) {
        'doc' {
            $rest = @($Arguments)
            if ($rest.Count -gt 0 -and -not $rest[0].StartsWith('-')) {
                $projectArgument = $rest[0]
                $rest = @($rest | Select-Object -Skip 1)
            }
            $docArguments = $rest
        }
        'run' {
            $rest = @($Arguments)
            if ($rest.Count -gt 0 -and $rest[0] -ne '--' -and (Test-Path -LiteralPath $rest[0] -PathType Container)) {
                $projectArgument = $rest[0]
                $rest = @($rest | Select-Object -Skip 1)
            }
            if ($rest.Count -gt 0 -and $rest[0] -eq '--') {
                $runArguments = @($rest | Select-Object -Skip 1)
            } elseif ($rest.Count -gt 0) {
                Write-Usage
            }
        }
        default {
            if ($Arguments.Count -gt 0) {
                $projectArgument = $Arguments[0]
                if ($Arguments.Count -gt 1) { Write-Usage }
            }
        }
    }

    $project = Find-Project -Candidate ($(if ($projectArgument) { $projectArgument } else { '.' }))
    $toml = Read-Toml -Path (Join-Path $project 'seed.toml')
    $lock = Read-ProjectLock -Project $project
    Assert-ProjectLock -Project $project -Toml $toml -Lock $lock

    $entry = if ($toml.Kind -eq 'lib') { "src/$($toml.Name).sd" } else { 'src/main.sd' }
    switch ($Command) {
        'check' {
            Check-ProjectEntry -Project $project -Entry $entry -Lock $lock
        }
        'build' {
            if ($toml.Kind -eq 'lib') {
                if (-not $IsWindows) {
                    Fail 'a kind = "lib" project currently builds only on Windows'
                }
                $major = ($toml.Version -split '\.')[0]
                $output = Join-Path $project "build/lib$($toml.Name)-$major.dll"
                Build-ProjectEntry -Project $project -Entry $entry -Output $output -Lock $lock `
                    -Extra @("lib=$($toml.Name)@$($toml.Version)") `
                    -Salt "lib $($toml.Version)"
                Write-Host "seed: built $output (identity lib$($toml.Name)-$major.dll)"
            }
            else {
                $output = Get-ProjectOutput -Project $project -Name $toml.Name
                $extra = @()
                $salt = ''
                if ($toml.Icon) {
                    $iconPath = Join-Path $project $toml.Icon
                    if (-not (Test-Path -LiteralPath $iconPath -PathType Leaf)) {
                        Fail "icon not found: $iconPath"
                    }
                    $iconPath = [System.IO.Path]::GetFullPath($iconPath)
                    $extra += "icon=$iconPath"
                    $salt = "icon $(Get-FileSha256 -Path $iconPath)"
                }
                Build-ProjectEntry -Project $project -Entry $entry -Output $output -Lock $lock `
                    -Extra $extra -Salt $salt
                Write-Host "seed: built $output"
            }
        }
        'run' {
            if ($toml.Kind -eq 'lib') {
                Fail "a library project has no main; build it with 'seed build'"
            }
            $output = Get-ProjectOutput -Project $project -Name $toml.Name
            Build-ProjectEntry -Project $project -Entry $entry -Output $output -Lock $lock
            $result = Invoke-Process -File $output -Arguments $runArguments -WorkingDirectory $project
            if ($result.Stdout) { Write-Host -NoNewline $result.Stdout }
            if ($result.Stderr) { [Console]::Error.Write($result.Stderr) }
            exit $result.ExitCode
        }
        'doc' {
            $outRel = 'build/doc'
            $checkFlag = $false
            $strictFlag = $false
            $privateFlag = $false
            $openFlag = $false
            for ($i = 0; $i -lt $docArguments.Count; $i++) {
                switch ($docArguments[$i]) {
                    '--out' {
                        if ($i + 1 -ge $docArguments.Count) { Write-Usage }
                        $i++
                        $outRel = $docArguments[$i]
                    }
                    '--check' { $checkFlag = $true }
                    '--strict' { $strictFlag = $true }
                    '--private' { $privateFlag = $true }
                    '--open' { $openFlag = $true }
                    default { Write-Usage }
                }
            }
            $docTool = Join-Path $ProjectScriptRoot 'seed_doc.sd'
            $mdTool = Join-Path $ProjectScriptRoot 'seed_doc_markdown.sd'
            if (-not (Test-Path -LiteralPath $docTool -PathType Leaf) -or
                -not (Test-Path -LiteralPath $mdTool -PathType Leaf)) {
                Fail "doc tool not found under $ProjectScriptRoot"
            }
            $temp = Join-Path ([IO.Path]::GetTempPath()) ('seed-doc-' + [guid]::NewGuid().ToString('N'))
            [void][IO.Directory]::CreateDirectory($temp)
            try {
                $exe = Join-Path $temp 'seed_doc.exe'
                $compile = Compile-Entry -Source $docTool -Output $exe
                if ($compile.ExitCode -ne 0) { Fail "doc tool compile failed`n$($compile.Stderr)" }
                $outAbs = if ([IO.Path]::IsPathRooted($outRel)) { $outRel } else { Join-Path $project $outRel }
                if (-not $checkFlag) {
                    foreach ($sub in @('api', 'guide', 'static')) {
                        [void][IO.Directory]::CreateDirectory((Join-Path $outAbs $sub))
                    }
                }
                $conf = Join-Path $temp 'doc.conf'
                $lines = @('project=.', "out=$outRel", "check=$([int]$checkFlag)",
                           "strict=$([int]$strictFlag)", "private=$([int]$privateFlag)")
                [IO.File]::WriteAllText($conf, ($lines -join "`n") + "`n")
                $run = Invoke-Process -File $exe -Arguments @($conf) -WorkingDirectory $project
                if ($run.Stdout) { Write-Host -NoNewline $run.Stdout }
                if ($run.Stderr) { [Console]::Error.Write($run.Stderr) }
                if ($openFlag -and $run.ExitCode -eq 0) {
                    Start-Process (Join-Path $outAbs 'index.html')
                }
                exit $run.ExitCode
            } finally {
                Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
        'test' {
            $tests = @(Get-ChildItem -LiteralPath (Join-Path $project 'tests') -Filter '*.sd' -File -ErrorAction SilentlyContinue | Sort-Object Name)
            $count = 0
            foreach ($test in $tests) {
                $relative = "tests/$($test.Name)"
                $snapshot = New-Snapshot -Project $project -Entry $relative -Lock $lock
                try {
                    $entryPath = Join-Path $snapshot.Path $snapshot.Entry
                    $output = Join-Path $snapshot.Path '.seed-test'
                    if ($IsWindows) { $output += '.exe' }
                    $compile = Compile-Entry -Source $entryPath -Output $output
                    if ($compile.ExitCode -ne 0) {
                        Fail "test compile failed: $relative`n$($compile.Stderr)"
                    }
                    if (-not $IsWindows) { & chmod 755 $output 2>$null }
                    $run = Invoke-Process -File $output -Arguments @() -WorkingDirectory $snapshot.Path -TimeoutSeconds 120
                    if ($run.Stdout) { Write-Host -NoNewline $run.Stdout }
                    if ($run.ExitCode -ne 0) {
                        Fail "test failed ($($run.ExitCode)): $relative`n$($run.Stderr)"
                    }
                } finally {
                    if (Test-Path -LiteralPath $snapshot.Temp) {
                        Remove-Item -LiteralPath $snapshot.Temp -Recurse -Force -ErrorAction SilentlyContinue
                    }
                }
                Write-Host "seed: test ok ($relative)"
                $count++
            }
            Write-Host "seed: tests passed ($count)"
        }
        default { Write-Usage }
    }
}

function Invoke-PackageCommand {
    param([string[]]$Arguments = @())

    if ($Arguments.Count -lt 1) { Write-Usage }
    $subcommand = $Arguments[0]
    $projectArgument = if ($Arguments.Count -ge 2) { $Arguments[1] } else { '.' }
    if ($Arguments.Count -gt 2) { Write-Usage }
    $project = Find-Project -Candidate $projectArgument
    $toml = Read-Toml -Path (Join-Path $project 'seed.toml')

    switch ($subcommand) {
        'resolve' {
            Write-ProjectLock -Project $project -Toml $toml
            Write-Host 'seed: resolved local dependencies'
        }
        'install' {
            $lock = Read-ProjectLock -Project $project
            Assert-ProjectLock -Project $project -Toml $toml -Lock $lock
            Write-Host 'seed: local dependencies are ready'
        }
        'verify' {
            $lock = Read-ProjectLock -Project $project
            Assert-ProjectLock -Project $project -Toml $toml -Lock $lock
            Write-Host 'seed: dependencies verified'
        }
        default { Write-Usage }
    }
}

# --- dispatch ---------------------------------------------------------------

$argv = @($args)
if ($argv.Count -eq 0) { Write-Usage }
$command = $argv[0]
if ($command -in @('--help', '-h', 'help')) { Write-Usage -Status 0 }
$rest = @($argv | Select-Object -Skip 1)

switch ($command) {
    'new' {
        if ($rest.Count -lt 1 -or $rest.Count -gt 2) { Write-Usage }
        $name = $rest[0]
        $dir = if ($rest.Count -eq 2) { $rest[1] } else { $rest[0] }
        New-ProjectFiles -Name $name -Directory $dir
        Write-Host "seed: created project $name at $dir"
    }
    'init' {
        if ($rest.Count -gt 1) { Write-Usage }
        $dir = if ($rest.Count -eq 1) { $rest[0] } else { '.' }
        $name = Get-ProjectNameFromDirectory -Directory $dir
        New-ProjectFiles -Name $name -Directory $dir -AllowExisting
        Write-Host "seed: initialized project at $dir"
    }
    'check' {
        Assert-Compiler
        Invoke-ProjectCommand -Command 'check' -Arguments $rest
    }
    'build' {
        Assert-Compiler
        Invoke-ProjectCommand -Command 'build' -Arguments $rest
    }
    'run' {
        Assert-Compiler
        Invoke-ProjectCommand -Command 'run' -Arguments $rest
    }
    'cache' {
        $runner = Get-SeedRun
        $all = @('cache') + $rest
        & $runner @all
        exit $LASTEXITCODE
    }
    'test' {
        Assert-Compiler
        Invoke-ProjectCommand -Command 'test' -Arguments $rest
    }
    'doc' {
        Assert-Compiler
        Invoke-ProjectCommand -Command 'doc' -Arguments $rest
    }
    'pkg' {
        Assert-Compiler
        Invoke-PackageCommand -Arguments $rest
    }
    default { Write-Usage }
}
exit 0
