#!/usr/bin/env pwsh
# Seed script mode for Windows (and pwsh on macOS/Linux):
# compile FILE.sd into the seed binary cache and run it.
#
# Layout (SEED_BIN overrides the cache root):
#   <cache>/seed/bin/scripts/<name>-<hash12>[.exe]
#   <cache>/seed/bin/scripts/index/<pathhash>.meta
#   <cache>/seed/bin/scripts/<pathhash>.lock
#
# The binary is content-addressed over the source, its relative import closure,
# the compiler identity, the target and the flags. A matching size/mtime reuses
# it without hashing; a touch alone refreshes the metadata. The idle TTL
# (default 24h) collects entries, so a script used every day never rebuilds.

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$onWindows = [System.Runtime.InteropServices.RuntimeInformation]::IsOSPlatform(
    [System.Runtime.InteropServices.OSPlatform]::Windows)
$onMac = [System.Runtime.InteropServices.RuntimeInformation]::IsOSPlatform(
    [System.Runtime.InteropServices.OSPlatform]::OSX)

$Here = $PSScriptRoot
$Seedc = if ($env:SEEDC_BIN) {
    $env:SEEDC_BIN
} else {
    $candidate = Join-Path $Here '..\compiler\seedc.exe'
    if (Test-Path -LiteralPath $candidate -PathType Leaf) { $candidate }
    else { Join-Path $Here '..\compiler\seedc-native' }
}

$CacheRoot = if ($env:SEED_BIN) {
    $env:SEED_BIN
} elseif ($onWindows) {
    $base = if ($env:LOCALAPPDATA) { $env:LOCALAPPDATA } else { $env:USERPROFILE }
    Join-Path $base 'Seed/bin'
} else {
    $base = if ($env:XDG_CACHE_HOME) { $env:XDG_CACHE_HOME } else { Join-Path $HOME '.cache' }
    Join-Path $base 'seed/bin'
}

$Scripts = Join-Path $CacheRoot 'scripts'
$Index = Join-Path $Scripts 'index'
$Ttl = if ($env:SEED_SCRIPT_TTL) { [int]$env:SEED_SCRIPT_TTL } else { 86400 }
$MaxBytes = if ($env:SEED_SCRIPT_MAX_BYTES) { [int64]$env:SEED_SCRIPT_MAX_BYTES } else { 536870912 }
$NoCache = ($env:SEED_SCRIPT_CACHE -eq '0')
$ClearCache = $false
$KeepBin = ''

function Fail([string]$Message) {
    [Console]::Error.WriteLine("seed: $Message")
    exit 1
}

function Write-Usage([int]$Status = 2) {
    [Console]::Error.WriteLine(@'
usage:
  seed run FILE.sd [--] [ARG...]
  seed run --clear-cache FILE.sd [ARG...]
  seed cache stat
  seed cache clean [--all]

Scripts are compiled into the seed binary cache (SEED_BIN, default
%LOCALAPPDATA%\Seed\bin) and reused until their content changes. The cache is
collected after SEED_SCRIPT_TTL seconds of idle time (default 86400; 0 keeps
entries forever). SEED_SCRIPT_CACHE=0 or --no-cache bypasses reuse.
'@)
    exit $Status
}

function Get-Target {
    if ($onWindows) { return 'windows' }
    if ($onMac) {
        $arch = [System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture
        if ($arch -eq [System.Runtime.InteropServices.Architecture]::Arm64) { return 'macos-arm64' }
        return 'macos-x86-64'
    }
    return $null
}

function Get-Sha256([string]$Text) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $bytes = [System.Text.Encoding]::UTF8.GetBytes($Text)
        return ([System.BitConverter]::ToString($sha.ComputeHash($bytes)) -replace '-', '').ToLowerInvariant()
    } finally { $sha.Dispose() }
}

function Get-FileSha256([string]$Path) {
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Read-Meta([string]$Path) {
    $map = @{}
    if (Test-Path -LiteralPath $Path -PathType Leaf) {
        foreach ($line in [IO.File]::ReadAllLines($Path)) {
            $i = $line.IndexOf('=')
            if ($i -gt 0) { $map[$line.Substring(0, $i)] = $line.Substring($i + 1) }
        }
    }
    return $map
}

function Write-Meta([string]$Path, $Map) {
    $tmp = "$Path.tmp.$PID"
    $lines = @($Map.GetEnumerator() | Sort-Object Name | ForEach-Object { "$($_.Name)=$($_.Value)" })
    [IO.File]::WriteAllText($tmp, ($lines -join "`n") + "`n", (New-Object System.Text.UTF8Encoding($false)))
    Move-Item -LiteralPath $tmp -Destination $Path -Force
}

function Test-PlainPath([string]$Path) {
    if (Test-Path -LiteralPath $Path) {
        $item = Get-Item -LiteralPath $Path -Force
        if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
            Fail "cache path is a symlink: $Path"
        }
    }
}

function Get-Stat([string]$Name) {
    $stats = Join-Path $Scripts '.stats'
    $m = Read-Meta $stats
    if ($m.ContainsKey($Name)) { return [int64]$m[$Name] }
    return 0
}

function Bump-Stat([string]$Name) {
    $stats = Join-Path $Scripts '.stats'
    $m = Read-Meta $stats
    $v = 0
    if ($m.ContainsKey($Name)) { $v = [int64]$m[$Name] }
    $m[$Name] = "$($v + 1)"
    Write-Meta $stats $m
}

function Get-Closure([string]$Source) {
    $seen = @{}
    $out = New-Object System.Collections.Generic.List[string]
    $stack = New-Object System.Collections.Generic.Stack[string]
    $stack.Push($Source)
    while ($stack.Count -gt 0) {
        $file = $stack.Pop()
        $real = [IO.Path]::GetFullPath($file)
        if ($seen.ContainsKey($real)) { continue }
        $seen[$real] = $true
        $out.Add($real)
        $dir = [IO.Path]::GetDirectoryName($real)
        $text = [IO.File]::ReadAllText($real)
        foreach ($m in [regex]::Matches($text, '(?m)^[ \t]*import[ \t]+"([^"]+)"')) {
            $dep = $m.Groups[1].Value
            if (-not [IO.Path]::IsPathRooted($dep)) { $dep = Join-Path $dir $dep }
            if (-not (Test-Path -LiteralPath $dep -PathType Leaf)) {
                Fail "import not found: $($m.Groups[1].Value) (from $real)"
            }
            $stack.Push($dep)
        }
    }
    return $out
}

function Get-ClosureHash([string[]]$Files) {
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append("compiler=$CompilerId`n")
    [void]$sb.Append("target=$Target`n")
    [void]$sb.Append("flags=$Flags`n")
    foreach ($f in $Files) {
        [void]$sb.Append("file=$f`n")
        [void]$sb.Append([IO.File]::ReadAllText($f))
        [void]$sb.Append("`n")
    }
    return (Get-Sha256 $sb.ToString()).Substring(0, 16)
}

function Invoke-Gc {
    $stamp = Join-Path $Scripts '.gc'
    $now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    $due = $true
    if (Test-Path -LiteralPath $stamp -PathType Leaf) {
        $last = [int64]([IO.File]::ReadAllText($stamp).Trim())
        if ($now - $last -lt 3600) { $due = $false }
    }
    if ($due) {
        [IO.File]::WriteAllText($stamp, "$now")
        if ($Ttl -ne 0 -and (Test-Path -LiteralPath $Index -PathType Container)) {
            foreach ($meta in Get-ChildItem -LiteralPath $Index -Filter '*.meta' -File) {
                $m = Read-Meta $meta.FullName
                $used = if ($m.ContainsKey('last_used')) { [int64]$m['last_used'] } else { 0 }
                if ($now - $used -gt $Ttl) {
                    if ($m.ContainsKey('binary')) { Remove-Item -LiteralPath (Join-Path $Scripts $m['binary']) -Force -ErrorAction SilentlyContinue }
                    Remove-Item -LiteralPath $meta.FullName -Force -ErrorAction SilentlyContinue
                }
            }
        }
    }
    if (-not (Test-Path -LiteralPath $Index -PathType Container)) { return }
    $entries = @()
    $total = [int64]0
    foreach ($meta in Get-ChildItem -LiteralPath $Index -Filter '*.meta' -File) {
        $m = Read-Meta $meta.FullName
        if (-not $m.ContainsKey('binary')) { continue }
        $bin = $m['binary']
        $path = Join-Path $Scripts $bin
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { continue }
        $len = [int64](Get-Item -LiteralPath $path).Length
        $used = if ($m.ContainsKey('last_used')) { [int64]$m['last_used'] } else { 0 }
        $entries += [pscustomobject]@{ Used = $used; Meta = $meta.FullName; Bin = $bin; Len = $len }
        $total += $len
    }
    if ($total -le $MaxBytes) { return }
    foreach ($entry in ($entries | Sort-Object Used)) {
        if ($total -le $MaxBytes) { break }
        if ($entry.Bin -eq $KeepBin) { continue }
        Remove-Item -LiteralPath (Join-Path $Scripts $entry.Bin) -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $entry.Meta -Force -ErrorAction SilentlyContinue
        $total -= $entry.Len
    }
}

function Show-CacheStat {
    $n = 0; $bytes = 0
    if (Test-Path -LiteralPath $Index -PathType Container) {
        foreach ($meta in Get-ChildItem -LiteralPath $Index -Filter '*.meta' -File) {
            $n++
            $m = Read-Meta $meta.FullName
            if ($m.ContainsKey('binary')) {
                $bin = Join-Path $Scripts $m['binary']
                if (Test-Path -LiteralPath $bin -PathType Leaf) { $bytes += (Get-Item -LiteralPath $bin).Length }
            }
        }
    }
    Write-Output "scripts=$n bytes=$bytes max_bytes=$MaxBytes dir=$Scripts ttl=$Ttl hits=$(Get-Stat 'hits') misses=$(Get-Stat 'misses') compiles=$(Get-Stat 'compiles')"
}

function Clear-Cache([string]$Mode) {
    $now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    if (Test-Path -LiteralPath $Index -PathType Container) {
        foreach ($meta in Get-ChildItem -LiteralPath $Index -Filter '*.meta' -File) {
            $m = Read-Meta $meta.FullName
            $used = if ($m.ContainsKey('last_used')) { [int64]$m['last_used'] } else { 0 }
            if ($Mode -eq '--all' -or $Ttl -eq 0 -or ($now - $used) -gt $Ttl) {
                if ($m.ContainsKey('binary')) { Remove-Item -LiteralPath (Join-Path $Scripts $m['binary']) -Force -ErrorAction SilentlyContinue }
                Remove-Item -LiteralPath $meta.FullName -Force -ErrorAction SilentlyContinue
            }
        }
    }
    Remove-Item -LiteralPath (Join-Path $Scripts '.gc') -Force -ErrorAction SilentlyContinue
    [Console]::Error.WriteLine("seed: cache cleaned ($(if ($Mode) { $Mode } else { 'expired entries' }))")
}

# ---- argument handling ----------------------------------------------------

$argv = @($args)
if ($argv.Count -gt 0 -and $argv[0] -eq 'cache') {
    if ($argv.Count -lt 2 -or $argv[1] -eq 'stat') { Show-CacheStat; exit 0 }
    if ($argv[1] -eq 'clean') { Clear-Cache $(if ($argv.Count -gt 2) { $argv[2] } else { $null }); exit 0 }
    Write-Usage
}

$rest = New-Object System.Collections.Generic.List[string]
$source = $null
$i = 0
while ($i -lt $argv.Count) {
    $a = $argv[$i]
    if ($a -eq '--no-cache') { $NoCache = $true; $i++; continue }
    if ($a -eq '--clear-cache') { $ClearCache = $true; $i++; continue }
    if ($a -eq '--') { $i++; break }
    if ($a -like '-*' -and $null -eq $source) { Write-Usage }
    if ($null -eq $source) {
        $source = $a
        $i++
        break
    }
    $i++
}
while ($i -lt $argv.Count) { $rest.Add($argv[$i]); $i++ }
$ScriptArgs = $rest.ToArray()

if ($null -eq $source) { Write-Usage }
if ($source -notmatch '\.sd$') { Fail "not a Seed source file: $source" }
if (-not (Test-Path -LiteralPath $source -PathType Leaf)) { Fail "no such file: $source" }
if (-not (Test-Path -LiteralPath $Seedc -PathType Leaf)) { Fail "compiler not found: $Seedc" }

$SourceAbs = [IO.Path]::GetFullPath($source)
$Target = Get-Target
$Flags = if ($env:SEED_SCRIPT_FLAGS) { $env:SEED_SCRIPT_FLAGS } else { '' }
$CompilerInfo = Get-Item -LiteralPath $Seedc
$CompilerId = "$($CompilerInfo.Length):$($CompilerInfo.LastWriteTimeUtc.Ticks)"

Test-PlainPath $CacheRoot
Test-PlainPath $Scripts
Test-PlainPath $Index
[void][IO.Directory]::CreateDirectory($Index)
Test-PlainPath $CacheRoot
Test-PlainPath $Scripts
Test-PlainPath $Index
if ($ClearCache) { Clear-Cache '--all' }

$PathKey = (Get-Sha256 $SourceAbs).Substring(0, 16)
$Meta = Join-Path $Index "$PathKey.meta"
$Name = [IO.Path]::GetFileNameWithoutExtension($SourceAbs)
$Size = (Get-Item -LiteralPath $SourceAbs).Length
$MTime = (Get-Item -LiteralPath $SourceAbs).LastWriteTimeUtc.Ticks
$Ext = if ($onWindows) { '.exe' } else { '' }

# Fast path: unchanged stat, compiler, target and flags.
if (-not $NoCache -and (Test-Path -LiteralPath $Meta -PathType Leaf)) {
    $m = Read-Meta $Meta
    $binName = if ($m.ContainsKey('binary')) { $m['binary'] } else { '' }
    $bin = Join-Path $Scripts $binName
    if ($binName -ne '' -and
        $m.ContainsKey('size') -and $m['size'] -eq "$Size" -and
        $m.ContainsKey('mtime') -and $m['mtime'] -eq "$MTime" -and
        $m.ContainsKey('compiler') -and $m['compiler'] -eq $CompilerId -and
        $m.ContainsKey('target') -and $m['target'] -eq "$Target" -and
        $m.ContainsKey('flags') -and $m['flags'] -eq $Flags -and
        (Test-Path -LiteralPath $bin -PathType Leaf)) {
        $m['last_used'] = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
        Write-Meta $Meta $m
        Bump-Stat 'hits'
        $KeepBin = $binName
        Invoke-Gc
        Test-PlainPath $bin
        & $bin @ScriptArgs
        exit $LASTEXITCODE
    }
}

$files = @(Get-Closure $SourceAbs)
$hash = Get-ClosureHash $files
$BinName = "$Name-$hash$Ext"
$Bin = Join-Path $Scripts $BinName

# The content hash matches: only the stat cache needs refreshing.
if (-not $NoCache -and (Test-Path -LiteralPath $Meta -PathType Leaf)) {
    $m = Read-Meta $Meta
    if ($m.ContainsKey('hash') -and $m['hash'] -eq $hash -and
        $m.ContainsKey('compiler') -and $m['compiler'] -eq $CompilerId -and
        $m.ContainsKey('target') -and $m['target'] -eq "$Target" -and
        $m.ContainsKey('flags') -and $m['flags'] -eq $Flags -and
        (Test-Path -LiteralPath $Bin -PathType Leaf)) {
        $m['size'] = "$Size"
        $m['mtime'] = "$MTime"
        $m['last_used'] = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
        Write-Meta $Meta $m
        Bump-Stat 'hits'
        $KeepBin = $BinName
        Invoke-Gc
        Test-PlainPath $Bin
        & $Bin @ScriptArgs
        exit $LASTEXITCODE
    }
}

# Serialize compilation of the same source. Directory.CreateDirectory is
# idempotent, so the lock is an exclusive file handle (FileMode.CreateNew).
$Lock = Join-Path $Index "$PathKey.lock"
$lockStream = $null
$tries = 0
while ($null -eq $lockStream) {
    try {
        $lockStream = [IO.File]::Open($Lock, [IO.FileMode]::CreateNew,
            [IO.FileAccess]::Write, [IO.FileShare]::None)
    } catch [System.IO.IOException] {
        $tries++
        if ($tries -gt 600) { Fail "timed out waiting for compile lock: $Lock" }
        Start-Sleep -Milliseconds 100
    }
}

try {
    # Another process may have installed the binary while we waited.
    if (-not $NoCache -and (Test-Path -LiteralPath $Meta -PathType Leaf)) {
        $m = Read-Meta $Meta
        if ($m.ContainsKey('hash') -and $m['hash'] -eq $hash -and
            $m.ContainsKey('compiler') -and $m['compiler'] -eq $CompilerId -and
            $m.ContainsKey('target') -and $m['target'] -eq "$Target" -and
            $m.ContainsKey('flags') -and $m['flags'] -eq $Flags -and
            (Test-Path -LiteralPath $Bin -PathType Leaf)) {
            $m['size'] = "$Size"
            $m['mtime'] = "$MTime"
            $m['last_used'] = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
            Write-Meta $Meta $m
            Bump-Stat 'hits'
            $KeepBin = $BinName
            Invoke-Gc
            Test-PlainPath $Bin
            & $Bin @ScriptArgs
            exit $LASTEXITCODE
        }
    }

    Bump-Stat 'misses'
    Bump-Stat 'compiles'
    $tmp = Join-Path $Scripts ".tmp.$PID$Ext"
    Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
    $compileArgs = @($SourceAbs, $tmp)
    if ($Target) { $compileArgs += $Target }
    & $Seedc @compileArgs
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $tmp -PathType Leaf)) {
        Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
        Fail "compile failed: $source"
    }
    if ($onMac -and (Get-Command codesign -ErrorAction SilentlyContinue)) {
        & codesign --force --sign - $tmp 2>$null | Out-Null
    }
    Test-PlainPath $Bin
    Move-Item -LiteralPath $tmp -Destination $Bin -Force

    $now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    $metaMap = @{
        source = $SourceAbs
        size = "$Size"
        mtime = "$MTime"
        hash = $hash
        binary = $BinName
        compiler = $CompilerId
        target = "$Target"
        flags = $Flags
        created = "$now"
        last_used = "$now"
    }
    Write-Meta $Meta $metaMap
} finally {
    if ($null -ne $lockStream) { $lockStream.Dispose() }
    Remove-Item -LiteralPath $Lock -Force -ErrorAction SilentlyContinue
}

$KeepBin = $BinName
Invoke-Gc
Test-PlainPath $Bin
& $Bin @ScriptArgs
exit $LASTEXITCODE
