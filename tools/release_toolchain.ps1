#!/usr/bin/env pwsh
# release_toolchain.ps1 -- build a portable Seed toolchain artifact.
#
#   pwsh -NoProfile -File tools/release_toolchain.ps1 -Target windows-x86_64
#   pwsh -NoProfile -File tools/release_toolchain.ps1 -Target linux-x86_64 -Out dist
#
# The artifact is the installed prefix produced by seed_install (compiler,
# wrapper, helpers) plus docs, examples, spec and the stage-0 interpreter. It is
# archived, smoke-tested (hello, world) and recorded as dist/release-<target>.json.
# Windows builds run on Windows; Linux builds run on Linux. macOS is emitted by
# release_toolchain.sh on the Mac mini.

[CmdletBinding()]
param(
    [ValidateSet('windows-x86_64', 'linux-x86_64')]
    [string]$Target = 'windows-x86_64',
    [string]$Out = 'dist',
    [string]$Version = '',
    [switch]$SkipSmoke,
    [switch]$KeepStage
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$Root = Split-Path -Parent $PSScriptRoot
function Fail([string]$message) {
    [Console]::Error.WriteLine("release: $message")
    exit 1
}

if ([string]::IsNullOrWhiteSpace($Version)) {
    $Version = (Get-Content -LiteralPath (Join-Path $Root 'VERSION') -Raw).Trim()
}
if ($Target -eq 'windows-x86_64' -and -not $IsWindows) {
    Fail 'the windows-x86_64 artifact must be built on Windows'
}
if ($Target -eq 'linux-x86_64' -and $IsWindows) {
    Fail 'the linux-x86_64 artifact must be built on Linux (use GitHub Actions or the Linux host)'
}
if (-not $PSBoundParameters.ContainsKey('Out')) { $Out = 'dist' }
if (-not [System.IO.Path]::IsPathRooted($Out)) { $Out = Join-Path $Root $Out }
$Out = [System.IO.Path]::GetFullPath($Out)
New-Item -ItemType Directory -Path $Out -Force | Out-Null

$name = "seed-$Version-$Target"
$stage = Join-Path $Out $name
if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force }

Write-Host "release: installing the $Target toolchain into $stage"
$installer = Join-Path $Root 'tools/seed/seed_install.sd'
if ($Target -eq 'windows-x86_64') {
    $seed0 = Join-Path $Root 'bootstrap/seed0.exe'
    if (-not (Test-Path -LiteralPath $seed0 -PathType Leaf)) {
        & (Join-Path $PSScriptRoot 'seedbuild.ps1') 'build' `
            (Join-Path $Root 'compiler/seedc.sd') `
            '--out' (Join-Path $Root '.build/release-seedc.exe')
        if ($LASTEXITCODE -ne 0) { Fail "the stage-0 build failed (exit $LASTEXITCODE)" }
    }
    if (-not (Test-Path -LiteralPath $seed0 -PathType Leaf)) { Fail 'seed0.exe is missing' }
    & $seed0 $installer '--' $stage
    if ($LASTEXITCODE -ne 0) { Fail "seed_install.sd failed (exit $LASTEXITCODE)" }
}
else {
    $seed0 = Join-Path $Root 'bootstrap/seed0'
    if (-not (Test-Path -LiteralPath $seed0 -PathType Leaf)) {
        & make -C (Join-Path $Root 'bootstrap') seed0
        if ($LASTEXITCODE -ne 0) { Fail "the stage-0 build failed (exit $LASTEXITCODE)" }
    }
    & $seed0 $installer '--' $stage
    if ($LASTEXITCODE -ne 0) { Fail "seed_install.sd failed (exit $LASTEXITCODE)" }
}

# Keep the source docs, examples and spec with the toolchain so a release is
# self-contained and the site/CI can render the same files.
$share = Join-Path $stage 'share/seed'
New-Item -ItemType Directory -Path $share -Force | Out-Null
foreach ($item in @('docs', 'examples', 'spec', 'README.md', 'LICENSE', 'VERSION')) {
    $source = Join-Path $Root $item
    if (-not (Test-Path -LiteralPath $source)) { Fail "missing release input: $item" }
    Copy-Item -LiteralPath $source -Destination $share -Recurse -Force
}

# The stage-0 interpreter is the bootstrap fallback; it is not required to run
# the compiler but keeps the release self-hosting.
$seed0Source = if ($Target -eq 'windows-x86_64') {
    Join-Path $Root 'bootstrap/seed0.exe'
} else {
    Join-Path $Root 'bootstrap/seed0'
}
if (Test-Path -LiteralPath $seed0Source -PathType Leaf) {
    Copy-Item -LiteralPath $seed0Source -Destination (Join-Path $stage 'lib/seed') -Force
}

$seed = if ($Target -eq 'windows-x86_64') {
    Join-Path $stage 'bin/seed.cmd'
} else {
    Join-Path $stage 'bin/seed'
}
if (-not (Test-Path -LiteralPath $seed -PathType Leaf)) { Fail "the installed wrapper is missing: $seed" }
$compilerVersion = (& $seed '--version' 2>&1 | Out-String).Trim()
if ($LASTEXITCODE -ne 0) { Fail 'the installed wrapper did not report a version' }
Write-Host "release: $compilerVersion"

$smokeOutput = 'skipped'
$smokeDir = Join-Path $Out (".smoke-$Target")
if (-not $SkipSmoke) {
    if (Test-Path -LiteralPath $smokeDir) { Remove-Item -LiteralPath $smokeDir -Recurse -Force }
    New-Item -ItemType Directory -Path $smokeDir -Force | Out-Null
    $hello = Join-Path $smokeDir 'hello.sd'
    Set-Content -LiteralPath $hello -Value 'fn main() { print("hello, world"); }' -Encoding utf8NoBOM
    $helloOut = Join-Path $smokeDir $(if ($Target -eq 'windows-x86_64') { 'hello.exe' } else { 'hello' })
    & $seed $hello '-o' $helloOut
    if ($LASTEXITCODE -ne 0) { Fail 'the installed compiler failed to build hello.sd' }
    $smokeOutput = (& $helloOut 2>&1 | Out-String).Trim()
    if ($LASTEXITCODE -ne 0) { Fail 'the hello binary failed to run' }
    if ($smokeOutput -ne 'hello, world') { Fail "unexpected hello output: [$smokeOutput]" }
    Remove-Item -LiteralPath $smokeDir -Recurse -Force -ErrorAction SilentlyContinue
}

$archive = Join-Path $Out $(if ($Target -eq 'windows-x86_64') { "$name.zip" } else { "$name.tar.gz" })
if (Test-Path -LiteralPath $archive) { Remove-Item -LiteralPath $archive -Force }
if ($Target -eq 'windows-x86_64') {
    Compress-Archive -Path (Join-Path $stage '*') -DestinationPath $archive -CompressionLevel Optimal
}
else {
    & tar -czf $archive -C $stage .
    if ($LASTEXITCODE -ne 0) { Fail 'tar failed' }
}

$hash = (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash.ToLowerInvariant()
$bytes = (Get-Item -LiteralPath $archive).Length
$commit = ''
if (Test-Path -LiteralPath (Join-Path $Root '.git')) {
    $commit = (& git -C $Root rev-parse HEAD 2>$null | Out-String).Trim()
}

$record = [ordered]@{
    schema = 1
    version = $Version
    target = $Target
    commit = $commit
    built_at = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
    archive = (Split-Path -Leaf $archive)
    sha256 = $hash
    bytes = $bytes
    compiler_version = $compilerVersion
    smoke = $smokeOutput
    signing = 'unsigned'
}
$recordPath = Join-Path $Out "release-$Target.json"
$record | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $recordPath -Encoding utf8NoBOM
Write-Host "release: $archive ($bytes bytes)"
Write-Host "release: sha256 $hash"
Write-Host "release: record $recordPath"
if (-not $KeepStage) { Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue }
