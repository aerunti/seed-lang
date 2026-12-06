#!/usr/bin/env pwsh
# seedbuild.ps1 -- the Windows/PowerShell build path for the Seed compiler.
#
#   pwsh -NoProfile -File tools/seedbuild.ps1 build SOURCE --out OUTPUT [--cache DIR]
#
# The contract mirrors tools/seedbuild.sh: the cache key binds the build
# policy, the source closure, the seedc snapshot, the C toolchain banner and
# flags, the stage-0 sources, the platform and SEED_ALLOC/SEED_STACK. A cache
# hit is a compiler artifact produced by the same checker and toolchain.
#
# Windows uses only PowerShell 7 and native tools. It does not invoke Git Bash,
# MSYS2 or GNU coreutils. Linux and macOS keep using tools/seedbuild.sh.

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:SeedUnitsHelper = Join-Path (Join-Path $PSScriptRoot 'seed') 'seed_units.sd'
$script:SeedUnitsSeed0 = $null

function Get-SeedUnits {
    param(
        [Parameter(Mandatory = $true)][string]$Directory,
        [Parameter(Mandatory = $true)][string]$Main
    )
    if ($null -eq $script:SeedUnitsSeed0) {
        throw 'seed_units: the stage-0 interpreter is not available'
    }
    if (-not (Test-Path -LiteralPath $script:SeedUnitsHelper -PathType Leaf)) {
        throw "seed_units: helper not found: $script:SeedUnitsHelper"
    }
    $lines = @(& $script:SeedUnitsSeed0 $script:SeedUnitsHelper -- $Directory $Main)
    if ($LASTEXITCODE -ne 0) {
        throw 'seed_units: import closure failed'
    }
    return $lines
}

$Root = Split-Path -Parent $PSScriptRoot
$SeedcSource = Join-Path $Root 'compiler/seedc.sd'
$BootstrapDir = Join-Path $Root 'bootstrap'
$BuildPolicy = 'seedbuild-pwsh-v1'
$Stage0Cflags = if ($env:STAGE0_CFLAGS) { $env:STAGE0_CFLAGS } else { '-std=c11 -O2 -Wall -Wextra' }

function Fail {
    param([Parameter(Mandatory = $true)][string]$Message)
    [Console]::Error.WriteLine("seed build: $Message")
    exit 1
}

function Get-SeedPlatform {
    if ($IsWindows) { return 'windows/x86_64' }
    if ($IsMacOS) { return 'macos/' + [System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString().ToLowerInvariant() }
    return 'linux/' + [System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString().ToLowerInvariant()
}

function Get-SeedTarget {
    if ($IsWindows) { return 'windows' }
    return $null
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

function Get-CompilerBanner {
    param([Parameter(Mandatory = $true)][string]$Compiler)

    if (-not (Test-Path -LiteralPath $Compiler -PathType Leaf)) {
        Fail "C compiler not found: $Compiler"
    }
    $psi = [System.Diagnostics.ProcessStartInfo]::new()
    $psi.FileName = $Compiler
    $psi.ArgumentList.Add('--version')
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $process = [System.Diagnostics.Process]::Start($psi)
    $stdout = $process.StandardOutput.ReadToEnd()
    $stderr = $process.StandardError.ReadToEnd()
    $process.WaitForExit()
    if ($process.ExitCode -ne 0) {
        Fail "C compiler not usable: $Compiler`n$stderr"
    }
    return (($stdout + $stderr).Trim())
}

function Find-CCompiler {
    if ($env:CC) {
        $candidate = $env:CC
        if (Test-Path -LiteralPath $candidate -PathType Leaf) { return (Resolve-Path -LiteralPath $candidate).Path }
        $command = Get-Command $candidate -ErrorAction SilentlyContinue
        if ($command) { return $command.Source }
        Fail "C compiler not found: $candidate"
    }
    foreach ($name in @('gcc.exe', 'cc.exe', 'clang.exe', 'gcc', 'cc', 'clang')) {
        $command = Get-Command $name -ErrorAction SilentlyContinue
        if ($command) { return $command.Source }
    }
    Fail 'no C compiler found; install MinGW-w64 gcc and put gcc.exe on PATH, or set CC'
}

function Get-BootstrapSources {
    if (-not (Test-Path -LiteralPath $BootstrapDir -PathType Container)) {
        Fail "stage-0 sources not found in $BootstrapDir"
    }
    $sources = @(Get-ChildItem -LiteralPath $BootstrapDir -File |
        Where-Object { $_.Extension -in @('.c', '.h') -or $_.Name -eq 'Makefile' } |
        Sort-Object Name)
    if (-not ($sources | Where-Object { $_.Extension -eq '.c' })) {
        Fail "stage-0 sources not found in $BootstrapDir"
    }
    return $sources
}

function Get-Seed0Path {
    if ($IsWindows) { return (Join-Path $BootstrapDir 'seed0.exe') }
    return (Join-Path $BootstrapDir 'seed0')
}

function Test-Seed0Fresh {
    param([Parameter(Mandatory = $true)][string]$Seed0)

    if (-not (Test-Path -LiteralPath $Seed0 -PathType Leaf)) { return $false }
    $stamp = (Get-Item -LiteralPath $Seed0).LastWriteTimeUtc
    foreach ($source in (Get-BootstrapSources)) {
        if ($source.LastWriteTimeUtc -gt $stamp) { return $false }
    }
    return $true
}

function Ensure-Seed0 {
    $seed0 = Get-Seed0Path
    if (Test-Seed0Fresh -Seed0 $seed0) { return $seed0 }

    $compiler = Find-CCompiler
    $sources = @((Get-BootstrapSources) | Where-Object { $_.Extension -eq '.c' } | ForEach-Object { $_.FullName })
    $compileArguments = @($Stage0Cflags.Split(' ', [System.StringSplitOptions]::RemoveEmptyEntries)) + @('-I', $BootstrapDir) + $sources + @('-o', $seed0)
    Write-Host "seed build: building stage-0 ($(Split-Path -Leaf $compiler))"
    $result = Invoke-Process -File $compiler -Arguments $compileArguments -WorkingDirectory $Root
    if ($result.ExitCode -ne 0) {
        Fail "the stage-0 (seed0) build failed`n$($result.Stderr)"
    }
    if (-not (Test-Path -LiteralPath $seed0 -PathType Leaf)) {
        Fail 'the stage-0 build produced no interpreter'
    }
    return $seed0
}

function Invoke-Process {
    param(
        [Parameter(Mandatory = $true)][string]$File,
        [string[]]$Arguments = @(),
        [string]$WorkingDirectory = $Root,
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

function New-TempDirectory {
    $path = Join-Path ([System.IO.Path]::GetTempPath()) ('seedbuild-' + [guid]::NewGuid().ToString('N'))
    [void][System.IO.Directory]::CreateDirectory($path)
    return $path
}

function Copy-Unit {
    param(
        [Parameter(Mandatory = $true)][string]$SourceDir,
        [Parameter(Mandatory = $true)][string]$RelativePath,
        [Parameter(Mandatory = $true)][string]$Destination
    )

    $target = Join-Path $Destination $RelativePath
    $parent = Split-Path -Parent $target
    if ($parent) { [void][System.IO.Directory]::CreateDirectory($parent) }
    Copy-Item -LiteralPath (Join-Path $SourceDir $RelativePath) -Destination $target -Force
}

function Add-SnapshotUnits {
    param(
        [Parameter(Mandatory = $true)][string]$SourceDir,
        [Parameter(Mandatory = $true)][string[]]$Units,
        [Parameter(Mandatory = $true)][string]$Destination,
        [Parameter(Mandatory = $true)][string]$Label
    )

    foreach ($unit in $Units) {
        $target = Join-Path $Destination $unit
        if (Test-Path -LiteralPath $target -PathType Leaf) {
            $existing = Get-FileSha256 -Path $target
            $incoming = Get-FileSha256 -Path (Join-Path $SourceDir $unit)
            if ($existing -ne $incoming) {
                Fail "$Label module shadows an existing snapshot unit: $unit"
            }
            continue
        }
        Copy-Unit -SourceDir $SourceDir -RelativePath $unit -Destination $Destination
    }
}

function Get-ManifestText {
    param(
        [Parameter(Mandatory = $true)][string]$Snapshot,
        [string[]]$SeedcUnits = @(),
        [string[]]$SourceUnits = @(),
        [Parameter(Mandatory = $true)][string]$Compiler,
        [Parameter(Mandatory = $true)][string]$CompilerVersion
    )

    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add("build-policy $BuildPolicy")
    foreach ($unit in $SeedcUnits) {
        $path = Join-Path $Snapshot $unit
        $lines.Add("seedc/$unit $((Get-Item -LiteralPath $path).Length) $(Get-FileSha256 -Path $path)")
    }
    foreach ($unit in $SourceUnits) {
        $path = Join-Path $Snapshot $unit
        $lines.Add("source/$unit $((Get-Item -LiteralPath $path).Length) $(Get-FileSha256 -Path $path)")
    }
    $lines.Add("c-compiler $Compiler")
    $lines.Add("c-compiler-version $CompilerVersion")
    $lines.Add("c-flags $Stage0Cflags")
    $lines.Add("platform $(Get-SeedPlatform)")
    $target = Get-SeedTarget
    $lines.Add("target $(if ($target) { $target } else { 'native' })")
    $lines.Add("SEED_ALLOC $($env:SEED_ALLOC)")
    $lines.Add("SEED_STACK $($env:SEED_STACK)")
    foreach ($source in (Get-BootstrapSources)) {
        $lines.Add("stage0/$($source.Name) $($source.Length) $(Get-FileSha256 -Path $source.FullName)")
    }
    return ($lines -join "`n")
}

function Get-CacheDirectory {
    param([string]$Cache)

    if ([string]::IsNullOrWhiteSpace($Cache)) {
        if ($IsWindows) {
            $base = if ($env:LOCALAPPDATA) { $env:LOCALAPPDATA } else { $env:USERPROFILE }
            $Cache = Join-Path $base 'seed/cache'
        } else {
            $base = if ($env:XDG_CACHE_HOME) { $env:XDG_CACHE_HOME } else { Join-Path $HOME '.cache' }
            $Cache = Join-Path $base 'seed'
        }
    }
    [void][System.IO.Directory]::CreateDirectory($Cache)
    return ([System.IO.Path]::GetFullPath($Cache))
}

function Read-CacheEntry {
    param(
        [Parameter(Mandatory = $true)][string]$Cache,
        [Parameter(Mandatory = $true)][string]$Key,
        [Parameter(Mandatory = $true)][string]$Output
    )

    $entry = Join-Path $Cache "$Key.bin"
    $meta = Join-Path $Cache "$Key.sha256"
    if (-not (Test-Path -LiteralPath $entry -PathType Leaf) -or -not (Test-Path -LiteralPath $meta -PathType Leaf)) {
        return $false
    }
    $expected = ([System.IO.File]::ReadAllText($meta)).Trim().ToLowerInvariant()
    if ($expected -notmatch '^[0-9a-f]{64}$') { return $false }
    if ((Get-FileSha256 -Path $entry) -ne $expected) { return $false }
    $outputDir = Split-Path -Parent $Output
    if ($outputDir) { [void][System.IO.Directory]::CreateDirectory($outputDir) }
    Copy-Item -LiteralPath $entry -Destination $Output -Force
    return $true
}

function Write-CacheEntry {
    param(
        [Parameter(Mandatory = $true)][string]$Cache,
        [Parameter(Mandatory = $true)][string]$Key,
        [Parameter(Mandatory = $true)][string]$Source
    )

    $entry = Join-Path $Cache "$Key.bin"
    $meta = Join-Path $Cache "$Key.sha256"
    $entryTemp = Join-Path $Cache ".$Key.bin.$PID.tmp"
    $metaTemp = Join-Path $Cache ".$Key.sha256.$PID.tmp"
    Copy-Item -LiteralPath $Source -Destination $entryTemp -Force
    [System.IO.File]::WriteAllText($metaTemp, (Get-FileSha256 -Path $entryTemp) + "`n")
    Move-Item -LiteralPath $entryTemp -Destination $entry -Force
    Move-Item -LiteralPath $metaTemp -Destination $meta -Force
}

function Usage {
    [Console]::Error.WriteLine('usage: seedbuild.ps1 build SOURCE --out OUTPUT [--cache DIR]')
    exit 2
}

# --- argument parsing -------------------------------------------------------

$argv = @($args)
if ($argv.Count -lt 2 -or $argv[0] -ne 'build') { Usage }
$sourceArgument = $argv[1]
$output = $null
$cacheArgument = $null
$index = 2
while ($index -lt $argv.Count) {
    switch ($argv[$index]) {
        '--out' {
            if ($index + 1 -ge $argv.Count) { Usage }
            $output = $argv[$index + 1]
            $index += 2
        }
        '--cache' {
            if ($index + 1 -ge $argv.Count) { Usage }
            $cacheArgument = $argv[$index + 1]
            $index += 2
        }
        default { Usage }
    }
}
if ([string]::IsNullOrWhiteSpace($output)) { Usage }

$source = (Resolve-Path -LiteralPath $sourceArgument).Path
if (-not (Test-Path -LiteralPath $source -PathType Leaf)) {
    Fail "source not found: $sourceArgument"
}
$output = [System.IO.Path]::GetFullPath($output)
if ($source -eq $output) {
    Fail 'output cannot be the source file'
}

$cache = Get-CacheDirectory -Cache $cacheArgument
$temp = New-TempDirectory
try {
    $snapshot = Join-Path $temp 'snapshot'
    [void][System.IO.Directory]::CreateDirectory($snapshot)

    $script:SeedUnitsSeed0 = Ensure-Seed0
    $seedcDir = Split-Path -Parent $SeedcSource
    $seedcBase = Split-Path -Leaf $SeedcSource
    $seedcUnits = @(Get-SeedUnits -Directory $seedcDir -Main $seedcBase)
    Add-SnapshotUnits -SourceDir $seedcDir -Units $seedcUnits -Destination $snapshot -Label 'seedc'

    $sourceDir = Split-Path -Parent $source
    $sourceBase = Split-Path -Leaf $source
    if ($source -eq $SeedcSource) {
        $sourceUnits = $seedcUnits
    } else {
        if ($sourceBase -eq $seedcBase) {
            Fail "source and seedc snapshots would share the basename $sourceBase"
        }
        $sourceUnits = @(Get-SeedUnits -Directory $sourceDir -Main $sourceBase)
        Add-SnapshotUnits -SourceDir $sourceDir -Units $sourceUnits -Destination $snapshot -Label 'source'
    }

    $seedcSnapshot = Join-Path $snapshot $seedcBase
    $sourceSnapshot = Join-Path $snapshot $sourceBase

    $compiler = Find-CCompiler
    $compilerVersion = Get-CompilerBanner -Compiler $compiler

    $compilerKey = Get-TextSha256 -Text (Get-ManifestText -Snapshot $snapshot `
        -SeedcUnits $seedcUnits -SourceUnits @() -Compiler $compiler -CompilerVersion $compilerVersion)

    $native = Join-Path $temp 'compiler.bin'
    if (Read-CacheEntry -Cache $cache -Key $compilerKey -Output $native) {
        Write-Host 'seed build: compiler cache hit'
    } else {
        $seed0 = $script:SeedUnitsSeed0
        $compilerArguments = @($seedcSnapshot, '--', $seedcSnapshot, $native)
        $target = Get-SeedTarget
        if ($target) { $compilerArguments += $target }
        $result = Invoke-Process -File $seed0 -Arguments $compilerArguments -WorkingDirectory $snapshot
        if ($result.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $native -PathType Leaf)) {
            Fail "seedc did not compile under seed0`n$($result.Stderr)"
        }
        Write-CacheEntry -Cache $cache -Key $compilerKey -Source $native
        Write-Host 'seed build: compiler cache miss'
    }
    if (-not $IsWindows) { & chmod 755 $native 2>$null }

    $sourceKey = Get-TextSha256 -Text (Get-ManifestText -Snapshot $snapshot `
        -SeedcUnits $seedcUnits -SourceUnits $sourceUnits -Compiler $compiler -CompilerVersion $compilerVersion)

    $artifact = Join-Path $temp 'artifact.bin'
    if (Read-CacheEntry -Cache $cache -Key $sourceKey -Output $artifact) {
        $state = 'hit'
    } else {
        $buildArguments = @($sourceSnapshot, $artifact)
        $target = Get-SeedTarget
        if ($target) { $buildArguments += $target }
        $result = Invoke-Process -File $native -Arguments $buildArguments -WorkingDirectory $snapshot
        if ($result.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $artifact -PathType Leaf)) {
            Fail "the native compiler failed`n$($result.Stderr)"
        }
        Write-CacheEntry -Cache $cache -Key $sourceKey -Source $artifact
        $state = 'miss'
    }

    $outputDir = Split-Path -Parent $output
    if ($outputDir) { [void][System.IO.Directory]::CreateDirectory($outputDir) }
    Copy-Item -LiteralPath $artifact -Destination $output -Force
    if (-not $IsWindows) {
        & chmod 755 $output 2>$null
    }
    Write-Host "seed build: $state ($(Split-Path -Leaf $output))"
} finally {
    if (Test-Path -LiteralPath $temp) {
        Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue
    }
}
exit 0
