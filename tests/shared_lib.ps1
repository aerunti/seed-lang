#!/usr/bin/env pwsh
# shared_lib.ps1 - Windows PE DLL gate.
#
# A source with no `main` and at least one `pub fn` builds an IMAGE_FILE_DLL by
# default on the windows target; `shared-windows` forces it. The writer puts an
# export directory at the tail of .data, leaves AddressOfEntryPoint zero and
# keeps the base-relocation table. An executable imports the DLL by name
# through the existing extern/import machinery, and the loader resolves it from
# the executable's directory.
#
# The checks read the PE headers directly so the gate needs no objdump/dumpbin.

[CmdletBinding()]
param(
    [string]$Seedc = '',
    [string]$Work = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$Root = Split-Path -Parent $PSScriptRoot
if ([string]::IsNullOrWhiteSpace($Seedc)) { $Seedc = Join-Path $Root '.build/seedc.exe' }
if (-not (Test-Path -LiteralPath $Seedc -PathType Leaf)) {
    [Console]::Error.WriteLine("shared-lib: seedc not found: $Seedc")
    exit 1
}

$cleanup = $false
if ([string]::IsNullOrWhiteSpace($Work)) {
    $Work = Join-Path ([System.IO.Path]::GetTempPath()) ("seed-shared-" + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $Work | Out-Null
    $cleanup = $true
}

function Fail([string]$message) {
    [Console]::Error.WriteLine("shared-lib: FAIL - $message")
    exit 1
}

function Read-U16([byte[]]$b, [int]$o) { return [int]$b[$o] -bor ([int]$b[$o + 1] -shl 8) }
function Read-U32([byte[]]$b, [int]$o) {
    return [uint32]([int]$b[$o] -bor ([int]$b[$o + 1] -shl 8) -bor
                    ([int]$b[$o + 2] -shl 16) -bor ([int]$b[$o + 3] -shl 24))
}
function Read-U64([byte[]]$b, [int]$o) {
    return [uint64](Read-U32 $b $o) -bor ([uint64](Read-U32 $b ($o + 4)) -shl 32)
}

function Test-Contains-Text([byte[]]$b, [string]$text) {
    $needle = [System.Text.Encoding]::ASCII.GetBytes($text)
    $limit = $b.Length - $needle.Length
    for ($i = 0; $i -le $limit; $i++) {
        $ok = $true
        for ($j = 0; $j -lt $needle.Length; $j++) {
            if ($b[$i + $j] -ne $needle[$j]) { $ok = $false; break }
        }
        if ($ok) { return $true }
    }
    return $false
}

try {
    Set-Content -LiteralPath (Join-Path $Work 'libmath.sd') -Value @'
pub fn seed_add(a: int, b: int) -> int { return a + b; }
pub fn seed_mul(a: int, b: int) -> int { return a * b; }
'@

    Push-Location $Work
    try {
        # No `shared` word: the no-main + pub-fn policy makes this a DLL.
        & $Seedc 'libmath.sd' 'libmath.dll' windows
        if ($LASTEXITCODE -ne 0) { Fail "the library did not build (exit $LASTEXITCODE)" }
        $dllPath = Join-Path $Work 'libmath.dll'
        if (-not (Test-Path -LiteralPath $dllPath -PathType Leaf)) { Fail 'libmath.dll was not written' }

        $dll = [System.IO.File]::ReadAllBytes($dllPath)
        $lfanew = [int](Read-U32 $dll 0x3c)
        $chars = Read-U16 $dll ($lfanew + 22)
        if (($chars -band 0x2000) -eq 0) { Fail 'the COFF header does not set IMAGE_FILE_DLL' }
        $opt = $lfanew + 24
        $entry = Read-U32 $dll ($opt + 16)
        if ($entry -ne 0) { Fail 'a DLL must not have an entry point' }
        $exportRva = Read-U32 $dll ($opt + 112)
        $exportSize = Read-U32 $dll ($opt + 116)
        if ($exportRva -eq 0 -or $exportSize -eq 0) { Fail 'the export directory is empty' }
        foreach ($name in @('libmath.dll', 'seed_add', 'seed_mul')) {
            if (-not (Test-Contains-Text $dll $name)) { Fail "the DLL does not contain '$name'" }
        }

        # The versioned build records the package version in the PE image
        # version fields and publishes the major in the file name.
        & $Seedc 'libmath.sd' 'libmath-1.dll' windows lib=math@1.2.3
        if ($LASTEXITCODE -ne 0) { Fail "the versioned DLL did not build (exit $LASTEXITCODE)" }
        $ver = [System.IO.File]::ReadAllBytes((Join-Path $Work 'libmath-1.dll'))
        $verOpt = [int](Read-U32 $ver 0x3c) + 24
        $verMajor = Read-U16 $ver ($verOpt + 44)
        $verMinor = Read-U16 $ver ($verOpt + 46)
        if ($verMajor -ne 1 -or $verMinor -ne 2) {
            Fail "the PE image version is $verMajor.$verMinor, expected 1.2"
        }
        if (-not (Test-Contains-Text $ver 'seed_add')) { Fail 'the versioned DLL has no exports' }
        $infoPath = Join-Path $Work 'libinfo.txt'
        & $Seedc '--lib-info' (Join-Path $Work 'libmath-1.dll') $infoPath
        if ($LASTEXITCODE -ne 0) { Fail "lib-info failed on the DLL (exit $LASTEXITCODE)" }
        $info = Get-Content -LiteralPath $infoPath -Raw
        if ($info -notmatch 'version=1\.2') { Fail "lib-info did not report version=1.2: [$info]" }
        if ($info -notmatch 'name=libmath-1\.dll') {
            Fail "lib-info did not report the DLL name: [$info]"
        }
        $vi = (Get-Item -LiteralPath (Join-Path $Work 'libmath-1.dll')).VersionInfo
        if ($vi.FileVersion -ne '1.2.3') { Fail "VERSIONINFO FileVersion: [$($vi.FileVersion)]" }
        if ($vi.ProductVersion -ne '1.2.3') { Fail "VERSIONINFO ProductVersion: [$($vi.ProductVersion)]" }
        if ($vi.ProductName -ne 'libmath-1.dll') { Fail "VERSIONINFO ProductName: [$($vi.ProductName)]" }
        if ($vi.CompanyName -ne 'Seed') { Fail "VERSIONINFO CompanyName: [$($vi.CompanyName)]" }
        $verText = [System.Text.Encoding]::UTF8.GetString($ver)
        if ($verText -notmatch 'name="Seed\.libmath-1\.dll"') { Fail 'the DLL manifest has no assemblyIdentity' }
        if ($verText -notmatch 'requestedExecutionLevel level="asInvoker"') { Fail 'the DLL manifest has no trustInfo' }

        # The explicit mode word produces the same shape.
        & $Seedc 'libmath.sd' 'libmath-explicit.dll' shared-windows
        if ($LASTEXITCODE -ne 0) { Fail "the explicit shared-windows build failed (exit $LASTEXITCODE)" }
        $ex = [System.IO.File]::ReadAllBytes((Join-Path $Work 'libmath-explicit.dll'))
        $exChars = Read-U16 $ex ([int](Read-U32 $ex 0x3c) + 22)
        if (($exChars -band 0x2000) -eq 0) { Fail 'the explicit image is not a DLL' }

        Set-Content -LiteralPath (Join-Path $Work 'app.sd') -Value @'
extern fn seed_add(a: int, b: int) -> int from "libmath.dll";
extern fn seed_mul(a: int, b: int) -> int from "libmath.dll";

fn main() {
  unsafe {
    print(seed_add(2, 3));
    print(seed_mul(4, 5));
  }
}
'@
        $iconBytes = [Convert]::FromBase64String('AAABAAEAEBAAAAEAIACzAAAAFgAAAIlQTkcNChoKAAAADUlIRFIAAAAQAAAAEAgGAAAAH/P/YQAAAAFzUkdCAK7OHOkAAAAEZ0FNQQAAsY8L/GEFAAAACXBIWXMAAA7DAAAOwwHHb6hkAAAASElEQVQ4T2NgiLL5TxHGECAVYwiQijEEomz+4wPoajEMIAbgNIAUMAgNIBVgGECqIYPUAGINQdGDbgAhQ9DVYjWAJIwhQCIGAIrRnWEjGS13AAAAAElFTkSuQmCC')
        [System.IO.File]::WriteAllBytes((Join-Path $Work 'app.ico'), $iconBytes)
        & $Seedc 'app.sd' 'app.exe' windows "icon=$(Join-Path $Work 'app.ico')"
        if ($LASTEXITCODE -ne 0) { Fail "the executable did not build (exit $LASTEXITCODE)" }
        Add-Type -AssemblyName System.Drawing
        $exeIcon = [System.Drawing.Icon]::ExtractAssociatedIcon((Join-Path $Work 'app.exe'))
        if ($null -eq $exeIcon) { Fail 'the executable has no embedded icon' }

        $app = [System.IO.File]::ReadAllBytes((Join-Path $Work 'app.exe'))
        if (-not (Test-Contains-Text $app 'libmath.dll')) { Fail 'the executable does not import libmath.dll' }
        $appVi = (Get-Item -LiteralPath (Join-Path $Work 'app.exe')).VersionInfo
        if ($appVi.ProductName -ne 'app.exe') { Fail "executable VERSIONINFO ProductName: [$($appVi.ProductName)]" }

        $lc = (& $Seedc '--lib-check' (Join-Path $Work 'app.exe') (Join-Path $Work 'libmath.dll')) -join "`n"
        if ($LASTEXITCODE -ne 0) { Fail "lib-check rejected the matching DLL: [$lc]" }
        if ($lc -notmatch 'lib-check: ok') { Fail "lib-check did not report ok: [$lc]" }
        & $Seedc '--lib-check' (Join-Path $Work 'app.exe') (Join-Path $Work 'libmath-versioned.dll') *> $null
        if ($LASTEXITCODE -eq 0) { Fail 'lib-check accepted a DLL the app does not import' }

        $output = & (Join-Path $Work 'app.exe')
        if ($LASTEXITCODE -ne 0) { Fail "the executable did not run (exit $LASTEXITCODE)" }
        $joined = ($output -join "`n")
        if ($joined -ne "5`n20") { Fail "unexpected output: [$joined]" }
    }
    finally {
        Pop-Location
    }
}
finally {
    if ($cleanup) { Remove-Item -LiteralPath $Work -Recurse -Force -ErrorAction SilentlyContinue }
}

Write-Host 'shared-lib: ok'
exit 0
