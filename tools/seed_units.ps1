# seed_units.ps1 -- PowerShell twin of seed_units.sh.
#
# Get-SeedUnits DIR MAIN prints MAIN and every module it imports (transitively),
# one path relative to DIR per line, sorted. Imports are relative to the
# importing file and must stay inside DIR; subdirectories are allowed.
#
# This file has no side effects and is dot-sourced by seedbuild.ps1,
# seed_project.ps1 and the PowerShell test runners.

Set-StrictMode -Version Latest

function ConvertTo-SeedRelativePath {
    param([Parameter(Mandatory = $true)][string]$Path)

    $parts = $Path -split '[\\/]'
    $stack = [System.Collections.Generic.List[string]]::new()
    foreach ($part in $parts) {
        if ([string]::IsNullOrEmpty($part) -or $part -eq '.') { continue }
        if ($part -eq '..') {
            if ($stack.Count -eq 0) {
                throw "seed_units: import escapes the source directory: $Path"
            }
            $stack.RemoveAt($stack.Count - 1)
            continue
        }
        $stack.Add($part)
    }
    if ($stack.Count -eq 0) {
        throw "seed_units: invalid empty import: $Path"
    }
    return ($stack -join '/')
}

function Get-SeedImportList {
    param([Parameter(Mandatory = $true)][string]$File)

    if (-not (Test-Path -LiteralPath $File -PathType Leaf)) {
        throw "seed_units: imported module not found: $File"
    }
    $imports = [System.Collections.Generic.List[string]]::new()
    foreach ($line in [System.IO.File]::ReadLines($File)) {
        if ($line -match '^\s*import\s+"([^"]+)"\s*;') {
            $imports.Add($Matches[1])
        }
    }
    return $imports
}

function Get-SeedUnits {
    param(
        [Parameter(Mandatory = $true)][string]$Directory,
        [Parameter(Mandatory = $true)][string]$Main
    )

    $dirFull = [System.IO.Path]::GetFullPath($Directory)
    if (-not (Test-Path -LiteralPath $dirFull -PathType Container)) {
        throw "seed_units: source directory not found: $Directory"
    }

    $stack = [System.Collections.Generic.Stack[string]]::new()
    $stack.Push($Main)
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
    $out = [System.Collections.Generic.List[string]]::new()

    while ($stack.Count -gt 0) {
        $unit = $stack.Pop()
        if ($unit -match '^[\\/]' -or $unit -match '^[A-Za-z]:') {
            throw "seed_units: absolute import: $unit"
        }
        if (-not $seen.Add($unit)) { continue }
        $out.Add($unit)

        $path = Join-Path $dirFull $unit
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
            throw "seed_units: imported module not found: $path"
        }

        foreach ($rel in (Get-SeedImportList -File $path)) {
            if ($rel -match '^[\\/]' -or $rel -match '^[A-Za-z]:') {
                throw "seed_units: absolute import: $rel"
            }
            $parent = [System.IO.Path]::GetDirectoryName($unit)
            if ([string]::IsNullOrEmpty($parent)) {
                $joined = $rel
            } else {
                $joined = ($parent -replace '\\', '/') + '/' + $rel
            }
            $stack.Push((ConvertTo-SeedRelativePath -Path $joined))
        }
    }

    return @($out | Sort-Object -CaseSensitive)
}
