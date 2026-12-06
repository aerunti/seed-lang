[CmdletBinding()]
param(
    [string]$Seed0 = (Join-Path (Split-Path $PSScriptRoot -Parent) 'bootstrap/seed0.exe'),
    [int]$CompileTimeoutSeconds = 60,
    [int]$CaseTimeoutSeconds = 10,
    [switch]$CheckInstructions,
    [switch]$NoIsolatedDriveRoot,
    [switch]$KeepTemp
)

$ErrorActionPreference = 'Stop'
$Root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$Seed0 = (Resolve-Path $Seed0).Path
$Utf8 = [Text.UTF8Encoding]::new($false)
$Temp = Join-Path ([IO.Path]::GetTempPath()) ('seed-windows-corpus-' + [guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($Temp) | Out-Null

function Invoke-Native {
    param(
        [string]$FilePath,
        [string[]]$Arguments,
        [string]$WorkingDirectory,
        [int]$TimeoutSeconds
    )
    $info = [Diagnostics.ProcessStartInfo]::new()
    $info.FileName = $FilePath
    $info.WorkingDirectory = $WorkingDirectory
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $info.StandardOutputEncoding = $Utf8
    $info.StandardErrorEncoding = $Utf8
    foreach ($argument in $Arguments) { $info.ArgumentList.Add($argument) }

    $process = [Diagnostics.Process]::new()
    $process.StartInfo = $info
    if (-not $process.Start()) { throw "Could not start $FilePath" }
    $stdoutTask = $process.StandardOutput.ReadToEndAsync()
    $stderrTask = $process.StandardError.ReadToEndAsync()
    if (-not $process.WaitForExit($TimeoutSeconds * 1000)) {
        try { $process.Kill($true) } catch { }
        $process.WaitForExit()
        return [pscustomobject]@{ ExitCode = 124; Stdout = ''; Stderr = 'timeout' }
    }
    [void]$process.WaitForExit()
    return [pscustomobject]@{
        ExitCode = $process.ExitCode
        Stdout = $stdoutTask.GetAwaiter().GetResult()
        Stderr = $stderrTask.GetAwaiter().GetResult()
    }
}

function Read-U16([byte[]]$Bytes, [int]$Offset) {
    [BitConverter]::ToUInt16($Bytes, $Offset)
}
function Read-U32([byte[]]$Bytes, [int]$Offset) {
    [BitConverter]::ToUInt32($Bytes, $Offset)
}
function Read-U64([byte[]]$Bytes, [int]$Offset) {
    [BitConverter]::ToUInt64($Bytes, $Offset)
}
function Read-Ascii([byte[]]$Bytes, [int]$Offset, [int]$Length) {
    [Text.Encoding]::ASCII.GetString($Bytes, $Offset, $Length).Trim([char]0)
}

function Get-PeHeaderErrors([string]$Path) {
    $bytes = [IO.File]::ReadAllBytes($Path)
    $errors = [Collections.Generic.List[string]]::new()
    if ($bytes.Length -lt 512) { return @('image shorter than PE headers') }
    $checks = @(
        @((Read-U32 $bytes 60), 64, 'e_lfanew'),
        @((Read-U16 $bytes 68), 34404, 'machine'),
        @((Read-U16 $bytes 70), 3, 'sections'),
        @((Read-U16 $bytes 84), 240, 'optional header size'),
        @((Read-U16 $bytes 86), 34, 'COFF characteristics'),
        @((Read-U16 $bytes 88), 523, 'PE32+ magic'),
        @((Read-U32 $bytes 120), 4096, 'section alignment'),
        @((Read-U32 $bytes 124), 512, 'file alignment'),
        @((Read-U32 $bytes 148), 512, 'header size'),
        @((Read-U16 $bytes 156), 3, 'subsystem'),
        @((Read-U16 $bytes 158), 320, 'DYNAMIC_BASE|NX_COMPAT'),
        @((Read-U32 $bytes 196), 16, 'directory count'),
        @((Read-U32 $bytes 340), (Read-U32 $bytes 104), 'entry point RVA')
    )
    foreach ($check in $checks) {
        if ([uint64]$check[0] -ne [uint64]$check[1]) {
            $errors.Add("$($check[2])=$($check[0]), expected $($check[1])")
        }
    }
    if ((Read-U64 $bytes 112) -ne [uint64]5368709120) { $errors.Add('image base') }
    if ((Read-U64 $bytes 160) -ne [uint64]8388608) { $errors.Add('stack reserve') }
    if ((Read-U64 $bytes 168) -ne [uint64]8388608) { $errors.Add('stack commit') }
    if ((Read-U32 $bytes 104) -eq 0) { $errors.Add('empty entry point') }
    if ((Read-U32 $bytes 208) -eq 0 -or (Read-U32 $bytes 212) -eq 0) { $errors.Add('missing imports') }
    if ((Read-U32 $bytes 100) -ne 67108864) { $errors.Add('SizeOfUninitializedData is not the 64 MiB arena') }

    $relocRva = Read-U32 $bytes 240
    $relocSize = Read-U32 $bytes 244
    if ($relocRva -eq 0 -or $relocSize -eq 0) { $errors.Add('missing base relocations') }
    if ((Read-Ascii $bytes 328 8) -ne '.text') { $errors.Add('section 0 is not .text') }
    if ((Read-U32 $bytes 348) -ne 512) { $errors.Add('unexpected .text raw offset') }
    if ((Read-U32 $bytes 364) -ne 1610612768) { $errors.Add('unexpected .text flags') }
    if ((Read-Ascii $bytes 368 8) -ne '.data') { $errors.Add('section 1 is not .data') }

    $dataVirtualSize = Read-U32 $bytes 376
    $dataRva = Read-U32 $bytes 380
    $dataRawSize = Read-U32 $bytes 384
    $imageSize = Read-U32 $bytes 144
    if ((Read-U32 $bytes 404) -ne 3221225536) { $errors.Add('unexpected .data flags') }
    if ($relocRva -lt $dataRva -or $relocRva -ge ($dataRva + $dataVirtualSize)) { $errors.Add('relocations outside .data') }
    $importRva = Read-U32 $bytes 208
    if ($importRva -lt $dataRva -or $importRva -ge ($dataRva + $dataVirtualSize)) { $errors.Add('imports outside .data') }
    if ((Read-Ascii $bytes 408 8) -ne '.bss') { $errors.Add('section 2 is not .bss') }
    $bssVirtualSize = Read-U32 $bytes 416
    $bssRva = Read-U32 $bytes 420
    if ($bssVirtualSize -ne 67108864) { $errors.Add('.bss VirtualSize is not the 64 MiB arena') }
    if ((Read-U32 $bytes 424) -ne 0 -or (Read-U32 $bytes 428) -ne 0) { $errors.Add('.bss has raw file bytes') }
    if ((Read-U32 $bytes 444) -ne 3221225600) { $errors.Add('unexpected .bss flags') }
    if ($bssRva -lt ($dataRva + $dataVirtualSize)) { $errors.Add('.bss overlaps .data') }
    if ($imageSize -lt ($bssRva + $bssVirtualSize)) { $errors.Add('SizeOfImage too small for .bss') }
    return $errors.ToArray()
}

function Test-ByteEqual([byte[]]$Left, [byte[]]$Right) {
    if ($Left.Length -ne $Right.Length) { return $false }
    for ($i = 0; $i -lt $Left.Length; $i++) {
        if ($Left[$i] -ne $Right[$i]) { return $false }
    }
    return $true
}

$ok = 0; $refused = 0; $gaps = 0; $breaks = 0; $skipped = 0
$okList = [Collections.Generic.List[string]]::new()
$refusedList = [Collections.Generic.List[string]]::new()
$gapList = [Collections.Generic.List[string]]::new()
$breakList = [Collections.Generic.List[string]]::new()
$skipList = [Collections.Generic.List[string]]::new()
$substCommand = Get-Command subst.exe -ErrorAction SilentlyContinue
$substPath = if ($substCommand) { $substCommand.Source } else { $null }
$mappedDrive = $null
$driveRoot = $Temp
if (-not $NoIsolatedDriveRoot -and $substPath) {
    $inUse = @([IO.DriveInfo]::GetDrives() | ForEach-Object { $_.Name.Substring(0, 1).ToUpperInvariant() })
    foreach ($candidate in @('Z','Y','X','W','V','U','T','S','R','Q')) {
        if ($candidate -notin $inUse) { $mappedDrive = $candidate; break }
    }
    if ($mappedDrive) {
        & $substPath ("${mappedDrive}:") $Temp | Out-Null
        if ($LASTEXITCODE -eq 0 -and (Test-Path -LiteralPath "${mappedDrive}:\")) {
            $driveRoot = "${mappedDrive}:\"
            [IO.Directory]::CreateDirectory((Join-Path $driveRoot 'tmp')) | Out-Null
            [IO.Directory]::CreateDirectory((Join-Path $driveRoot 'dev')) | Out-Null
            # 40_loop_break_resource only opens and closes /dev/null. A local
            # empty file supplies that fixture without touching the real drive.
            [IO.File]::WriteAllBytes((Join-Path $driveRoot 'dev\null'), [byte[]]@())
        } else {
            Write-Warning 'SUBST is unavailable in this restricted session; absolute-drive-root cases will be reported as skipped.'
            $mappedDrive = $null
        }
    }
}
$absolutePathCases = @('40_loop_break_resource', '80_stored_result', 'result_file_bind', 'try_open_bind')

try {
    foreach ($source in Get-ChildItem (Join-Path $Root 'examples') -Filter '*.sd' | Sort-Object Name) {
        $name = $source.BaseName
        $golden = [IO.Path]::ChangeExtension($source.FullName, '.out')
        if (-not (Test-Path -LiteralPath $golden)) { continue }
        $exe = Join-Path $Temp ($name + '.exe')
        $compile = Invoke-Native $Seed0 @('compiler/seedc.sd', '--', ('examples/' + $name + '.sd'), $exe, 'windows') $Root $CompileTimeoutSeconds
        if ($compile.ExitCode -ne 0) {
            if ($compile.Stderr.Contains('not available on the Windows target')) {
                $refused++; $refusedList.Add($name); continue
            }
            $referenceError = Join-Path $Root ("tests/bootstrap/goldens/corpus/$name.err")
            if (Test-Path -LiteralPath $referenceError) {
                $linuxOut = Join-Path $Temp ($name + '.linux')
                $linux = Invoke-Native $Seed0 @('compiler/seedc.sd', '--', ('examples/' + $name + '.sd'), $linuxOut) $Root $CompileTimeoutSeconds
                $expectedError = [IO.File]::ReadAllText($referenceError, $Utf8)
                if ($linux.ExitCode -ne 0 -and $linux.Stderr -ceq $compile.Stderr -and $linux.Stderr -ceq $expectedError) {
                    $gaps++; $gapList.Add($name); continue
                }
            }
            $breaks++; $breakList.Add("$name (compile): $($compile.Stderr.Trim())"); continue
        }

        $headerErrors = @(Get-PeHeaderErrors $exe)
        if ($headerErrors.Count -gt 0) {
            $breaks++; $breakList.Add("$name (PE header): $($headerErrors -join '; ')"); continue
        }
        if ($CheckInstructions) {
            $disassembly = Invoke-Native 'objdump.exe' @('-d', $exe) $Root 30
            if ($disassembly.ExitCode -ne 0) {
                $breaks++; $breakList.Add("$name (objdump failed): $($disassembly.Stderr.Trim())"); continue
            }
            if ($disassembly.Stdout -match '(?im)^\s*[0-9a-f]+:\s+(?:[0-9a-f]{2}\s+)+syscall\b') {
                $breaks++; $breakList.Add("$name (contains syscall instruction in .text)"); continue
            }
        }

        if (-not $mappedDrive -and $name -in $absolutePathCases) {
            $skipped++; $skipList.Add($name); continue
        }

        $caseDir = Join-Path $driveRoot ('run-' + $name)
        [IO.Directory]::CreateDirectory($caseDir) | Out-Null
        $run = Invoke-Native $exe @() $caseDir $CaseTimeoutSeconds
        $wantedExit = if ($name -eq '70_exit') { 7 } else { 0 }
        if ($run.ExitCode -ne $wantedExit) {
            $breaks++; $breakList.Add("$name (exit $($run.ExitCode), expected $wantedExit): $($run.Stderr.Trim())"); continue
        }
        $gotBytes = $Utf8.GetBytes($run.Stdout)
        $wantedBytes = [IO.File]::ReadAllBytes($golden)
        if (-not (Test-ByteEqual $gotBytes $wantedBytes)) {
            $breaks++; $breakList.Add("$name (stdout differs; got $($gotBytes.Length) bytes, expected $($wantedBytes.Length))"); continue
        }
        $ok++; $okList.Add($name)
    }

    $tryExe = Join-Path $Temp 'try-composition.exe'
    $tryCompile = Invoke-Native $Seed0 @('compiler/seedc.sd', '--', 'tests/windows/try_composition.sd', $tryExe, 'windows') $Root $CompileTimeoutSeconds
    if ($tryCompile.ExitCode -ne 0) {
        $breaks++; $breakList.Add("try_composition (compile): $($tryCompile.Stderr.Trim())")
    } else {
        $tryRun = Invoke-Native $tryExe @() $Temp $CaseTimeoutSeconds
        $tryWant = $Utf8.GetBytes("true`nnumber error`n91`ndynamic 123`nindexed 23`nresource error`n9`ntrue`n")
        if ($tryRun.ExitCode -ne 0 -or -not (Test-ByteEqual ($Utf8.GetBytes($tryRun.Stdout)) $tryWant)) {
            $breaks++; $breakList.Add("try_composition (exit $($tryRun.ExitCode), stdout '$($tryRun.Stdout.Trim())')")
        } else {
            $ok++; $okList.Add('try_composition')
        }
    }

    $fileResourceExe = Join-Path $Temp 'try-file-resource.exe'
    $fileResourceCompile = Invoke-Native $Seed0 @('compiler/seedc.sd', '--', 'tests/windows/try_file_resource.sd', $fileResourceExe, 'windows') $Root $CompileTimeoutSeconds
    if ($fileResourceCompile.ExitCode -ne 0) {
        $breaks++; $breakList.Add("try_file_resource (compile): $($fileResourceCompile.Stderr.Trim())")
    } else {
        $fileResourceRun = Invoke-Native $fileResourceExe @() $Temp $CaseTimeoutSeconds
        $fileResourceWant = $Utf8.GetBytes("2`ntrue`nfailed as expected`ntrue`nlocal failed as expected`ntrue`n5`n6`ntrue`npair failed as expected`ntrue`nlocal pair failed as expected`ntrue`nopen failed as expected`ntrue`nmove failed as expected`ntrue`n1`n1`n73`ntrue`nargument failure`ntrue`n1`n71`ntrue`n1`ntrue`nargument failure`ntrue`n1`n72`ntrue`nargument failure`ntrue`n1`n74`ntrue`n1`n75`ntrue`nreverse failed as expected`ntrue`n1`n76`ntrue`n")
        if ($fileResourceRun.ExitCode -ne 0 -or -not (Test-ByteEqual ($Utf8.GetBytes($fileResourceRun.Stdout)) $fileResourceWant)) {
            $breaks++; $breakList.Add("try_file_resource (exit $($fileResourceRun.ExitCode), stdout '$($fileResourceRun.Stdout.Trim())')")
        } else {
            $ok++; $okList.Add('try_file_resource')
        }
    }

    $orderExe = Join-Path $Temp 'struct-field-order.exe'
    $orderCompile = Invoke-Native $Seed0 @('compiler/seedc.sd', '--', 'tests/windows/struct_field_order.sd', $orderExe, 'windows') $Root $CompileTimeoutSeconds
    if ($orderCompile.ExitCode -ne 0) {
        $breaks++; $breakList.Add("struct_field_order (compile): $($orderCompile.Stderr.Trim())")
    } else {
        $orderRun = Invoke-Native $orderExe @() $Temp $CaseTimeoutSeconds
        $orderWant = $Utf8.GetBytes("1`n2`n4`n3`n1`n2`n4`n3`n1`n2`n4`n3`n")
        if ($orderRun.ExitCode -ne 0 -or -not (Test-ByteEqual ($Utf8.GetBytes($orderRun.Stdout)) $orderWant)) {
            $breaks++; $breakList.Add("struct_field_order (exit $($orderRun.ExitCode), stdout '$($orderRun.Stdout.Trim())')")
        } else {
            $ok++; $okList.Add('struct_field_order')
        }
    }

    $resourceListExe = Join-Path $Temp 'resource-list.exe'
    $resourceListCompile = Invoke-Native $Seed0 @('compiler/seedc.sd', '--', 'tests/windows/resource_list.sd', $resourceListExe, 'windows') $Root $CompileTimeoutSeconds
    if ($resourceListCompile.ExitCode -ne 0) {
        $breaks++; $breakList.Add("resource_list (compile): $($resourceListCompile.Stderr.Trim())")
    } else {
        $resourceListRun = Invoke-Native $resourceListExe @() $Temp $CaseTimeoutSeconds
        $resourceListWant = $Utf8.GetBytes("9`n22`n9`n22`n2`n11`n33`n11`n33`n0`ntrue`nfailed`ntrue`n1`n1`n1`ntrue`n1`ntrue`n")
        if ($resourceListRun.ExitCode -ne 0 -or -not (Test-ByteEqual ($Utf8.GetBytes($resourceListRun.Stdout)) $resourceListWant)) {
            $breaks++; $breakList.Add("resource_list (exit $($resourceListRun.ExitCode), stdout '$($resourceListRun.Stdout.Trim())')")
        } else {
            $ok++; $okList.Add('resource_list')
        }
    }

    $indexExe = Join-Path $Temp 'list-index.exe'
    $indexCompile = Invoke-Native $Seed0 @('compiler/seedc.sd', '--', 'tests/windows/list_index.sd', $indexExe, 'windows') $Root $CompileTimeoutSeconds
    if ($indexCompile.ExitCode -ne 0) {
        $breaks++; $breakList.Add("list_index (compile): $($indexCompile.Stderr.Trim())")
    } else {
        $indexRun = Invoke-Native $indexExe @() $Temp $CaseTimeoutSeconds
        $indexWant = $Utf8.GetBytes("1`n2`n9`n1`n2`n5`n7`n2`nnew`ndynamic 17`ndynamic 17`ntrue`ntrue`ntrue`ntrue`ntrue`ntrue`nfalse`n44`n1`nindex failure`nindex failure`ntrue`n")
        if ($indexRun.ExitCode -ne 0 -or -not (Test-ByteEqual ($Utf8.GetBytes($indexRun.Stdout)) $indexWant)) {
            $breaks++; $breakList.Add("list_index (exit $($indexRun.ExitCode), stdout '$($indexRun.Stdout.Trim())')")
        } else {
            $ok++; $okList.Add('list_index')
        }
    }

    $literalExe = Join-Path $Temp 'struct-literal-arg.exe'
    $literalCompile = Invoke-Native $Seed0 @('compiler/seedc.sd', '--', 'tests/windows/struct_literal_arg.sd', $literalExe, 'windows') $Root $CompileTimeoutSeconds
    if ($literalCompile.ExitCode -ne 0) {
        $breaks++; $breakList.Add("struct_literal_arg (compile): $($literalCompile.Stderr.Trim())")
    } else {
        $literalRun = Invoke-Native $literalExe @() $Temp $CaseTimeoutSeconds
        $literalWant = $Utf8.GetBytes("1`n2`n7`n8`n1`n2`n4`n3`n8`nfailure`nfailure`nfailure`nfailure`nfailure`n2`ntrue`nfailure`ntrue`n")
        if ($literalRun.ExitCode -ne 0 -or -not (Test-ByteEqual ($Utf8.GetBytes($literalRun.Stdout)) $literalWant)) {
            $breaks++; $breakList.Add("struct_literal_arg (exit $($literalRun.ExitCode), stdout '$($literalRun.Stdout.Trim())')")
        } else {
            $ok++; $okList.Add('struct_literal_arg')
        }
    }

    foreach ($indexCase in @('list_index_oob_read', 'list_index_oob_write', 'resource_list_oob')) {
        $boundsExe = Join-Path $Temp ($indexCase + '.exe')
        $boundsCompile = Invoke-Native $Seed0 @('compiler/seedc.sd', '--', "tests/windows/$indexCase.sd", $boundsExe, 'windows') $Root $CompileTimeoutSeconds
        if ($boundsCompile.ExitCode -ne 0) {
            $breaks++; $breakList.Add("$indexCase (compile): $($boundsCompile.Stderr.Trim())")
        } else {
            $boundsRun = Invoke-Native $boundsExe @() $Temp $CaseTimeoutSeconds
            if ($boundsRun.ExitCode -eq 0 -or ($boundsRun.Stdout + $boundsRun.Stderr) -notmatch 'index out of bounds in List') {
                $breaks++; $breakList.Add("$indexCase did not report the bounds error")
            } else {
                $ok++; $okList.Add($indexCase)
            }
        }
    }

    # Focused backend boundary: three standard handles plus 61 simultaneously
    # live files fill the 64-slot Windows table. The next try_open must close
    # the just-created HANDLE and report the errno-shaped failure, not leak it
    # or return a live slot that aliases another descriptor.
    $fdExe = Join-Path $Temp 'windows-fd-limit.exe'
    $fdCompile = Invoke-Native $Seed0 @('compiler/seedc.sd', '--', 'tests/windows/fd_limit.sd', $fdExe, 'windows') $Root $CompileTimeoutSeconds
    if ($fdCompile.ExitCode -ne 0) {
        $breaks++; $breakList.Add("fd_limit (compile): $($fdCompile.Stderr.Trim())")
    } else {
        $fdHeaderErrors = @(Get-PeHeaderErrors $fdExe)
        if ($fdHeaderErrors.Count -gt 0) {
            $breaks++; $breakList.Add("fd_limit (PE header): $($fdHeaderErrors -join '; ')")
        } else {
            $fdDir = Join-Path $driveRoot 'run-fd-limit'
            [IO.Directory]::CreateDirectory($fdDir) | Out-Null
            $fdRun = Invoke-Native $fdExe @() $fdDir $CaseTimeoutSeconds
            $fdBytes = $Utf8.GetBytes($fdRun.Stdout)
            $fdWant = $Utf8.GetBytes("io error`n")
            if ($fdRun.ExitCode -ne 0 -or -not (Test-ByteEqual $fdBytes $fdWant)) {
                $breaks++; $breakList.Add("fd_limit (exit $($fdRun.ExitCode), stdout '$($fdRun.Stdout.Trim())'): expected recoverable EMFILE")
            } else {
                $ok++; $okList.Add('fd_limit')
            }
        }
    }

    # Opening a directory as a regular file omits FILE_FLAG_BACKUP_SEMANTICS;
    # CreateFileW must reject it with ERROR_ACCESS_DENIED, mapped to EACCES.
    $openDirectoryExe = Join-Path $Temp 'windows-open-directory-failure.exe'
    $openDirectoryCompile = Invoke-Native $Seed0 @('compiler/seedc.sd', '--', 'tests/windows/open_directory_failure.sd', $openDirectoryExe, 'windows') $Root $CompileTimeoutSeconds
    if ($openDirectoryCompile.ExitCode -ne 0) {
        $breaks++; $breakList.Add("open_directory_failure (compile): $($openDirectoryCompile.Stderr.Trim())")
    } else {
        $openDirectoryHeaderErrors = @(Get-PeHeaderErrors $openDirectoryExe)
        if ($openDirectoryHeaderErrors.Count -gt 0) {
            $breaks++; $breakList.Add("open_directory_failure (PE header): $($openDirectoryHeaderErrors -join '; ')")
        } else {
            $openDirectoryPath = Join-Path $Temp 'directory-as-file'
            [IO.Directory]::CreateDirectory($openDirectoryPath) | Out-Null
            $openDirectoryRun = Invoke-Native $openDirectoryExe @($openDirectoryPath) $Temp $CaseTimeoutSeconds
            if ($openDirectoryRun.ExitCode -ne 0 -or $openDirectoryRun.Stdout -cne "permission denied`n") {
                $breaks++; $breakList.Add("open_directory_failure (exit $($openDirectoryRun.ExitCode), stdout '$($openDirectoryRun.Stdout.Replace("`n", '\\n'))'): expected EACCES from CreateFileW")
            } else {
                $ok++; $okList.Add('open_directory_failure')
            }
        }
    }

    # The Windows beneath adapter must accept a child file and reject both
    # parent traversal and a junction that resolves outside the opened root.
    $beneathExe = Join-Path $Temp 'windows-beneath.exe'
    $beneathCompile = Invoke-Native $Seed0 @('compiler/seedc.sd', '--', 'tests/windows/beneath.sd', $beneathExe, 'windows') $Root $CompileTimeoutSeconds
    if ($beneathCompile.ExitCode -ne 0) {
        $breaks++; $breakList.Add("beneath (compile): $($beneathCompile.Stderr.Trim())")
    } else {
        $beneathHeaderErrors = @(Get-PeHeaderErrors $beneathExe)
        if ($beneathHeaderErrors.Count -gt 0) {
            $breaks++; $breakList.Add("beneath (PE header): $($beneathHeaderErrors -join '; ')")
        } else {
            $beneathBase = Join-Path $driveRoot 'run-beneath'
            $beneathRoot = Join-Path $beneathBase 'root'
            $beneathOutside = Join-Path $beneathBase 'outside'
            $beneathSibling = Join-Path $beneathBase 'root-sibling'
            [IO.Directory]::CreateDirectory((Join-Path $beneathRoot 'sub')) | Out-Null
            [IO.Directory]::CreateDirectory($beneathOutside) | Out-Null
            [IO.Directory]::CreateDirectory($beneathSibling) | Out-Null
            [IO.File]::WriteAllText((Join-Path $beneathRoot 'sub\safe.txt'), 'safe text', $Utf8)
            [IO.File]::WriteAllText((Join-Path $beneathOutside 'secret.txt'), 'secret', $Utf8)
            [IO.File]::WriteAllText((Join-Path $beneathSibling 'secret.txt'), 'sibling', $Utf8)
            $beneathFailures = [Collections.Generic.List[string]]::new()
            $insideRun = Invoke-Native $beneathExe @($beneathRoot, 'sub/safe.txt') $driveRoot $CaseTimeoutSeconds
            if ($insideRun.ExitCode -ne 0 -or $insideRun.Stdout -cne "OK:safe text`n") { $beneathFailures.Add("inside file was not read (exit $($insideRun.ExitCode), stdout '$($insideRun.Stdout.Replace("`n", '\\n'))')") }
            $parentRun = Invoke-Native $beneathExe @($beneathRoot, '../outside/secret.txt') $driveRoot $CaseTimeoutSeconds
            if ($parentRun.ExitCode -ne 0 -or $parentRun.Stdout -cne "ERR:io error`n") { $beneathFailures.Add("parent traversal was not refused (exit $($parentRun.ExitCode), stdout '$($parentRun.Stdout.Replace("`n", '\\n'))')") }
            $siblingRun = Invoke-Native $beneathExe @($beneathRoot, '../root-sibling/secret.txt') $driveRoot $CaseTimeoutSeconds
            if ($siblingRun.ExitCode -ne 0 -or $siblingRun.Stdout -cne "ERR:io error`n") { $beneathFailures.Add("root-prefix sibling was not refused (exit $($siblingRun.ExitCode), stdout '$($siblingRun.Stdout.Replace("`n", '\\n'))')") }
            $junctionPath = Join-Path $beneathRoot 'escape'
            try {
                New-Item -ItemType Junction -Path $junctionPath -Target $beneathOutside -ErrorAction Stop | Out-Null
                $junctionRun = Invoke-Native $beneathExe @($beneathRoot, 'escape/secret.txt') $driveRoot $CaseTimeoutSeconds
                if ($junctionRun.ExitCode -ne 0 -or $junctionRun.Stdout -cne "ERR:io error`n") { $beneathFailures.Add("junction escape was not refused (exit $($junctionRun.ExitCode), stdout '$($junctionRun.Stdout.Replace("`n", '\\n'))')") }
            } catch {
                $beneathFailures.Add("junction fixture failed: $($_.Exception.Message)")
            }
            if ($beneathFailures.Count -gt 0) {
                $breaks++; $breakList.Add("beneath ($($beneathFailures -join '; '))")
            } else {
                $ok++; $okList.Add('beneath')
            }
        }
    }

    # `read_dir` must use the requested directory, preserve UTF-8 names and
    # metadata, and sort rows lexically regardless of filesystem enumeration.
    $dirExe = Join-Path $Temp 'windows-read-dir.exe'
    $dirCompile = Invoke-Native $Seed0 @('compiler/seedc.sd', '--', 'tests/windows/read_dir.sd', $dirExe, 'windows') $Root $CompileTimeoutSeconds
    if ($dirCompile.ExitCode -ne 0) {
        $breaks++; $breakList.Add("read_dir (compile): $($dirCompile.Stderr.Trim())")
    } else {
        $dirHeaderErrors = @(Get-PeHeaderErrors $dirExe)
        if ($dirHeaderErrors.Count -gt 0) {
            $breaks++; $breakList.Add("read_dir (PE header): $($dirHeaderErrors -join '; ')")
        } else {
            $dirFixture = Join-Path $driveRoot 'run-read-dir'
            [IO.Directory]::CreateDirectory($dirFixture) | Out-Null
            [IO.Directory]::CreateDirectory((Join-Path $dirFixture 'omega')) | Out-Null
            [IO.File]::WriteAllText((Join-Path $dirFixture 'zulu.txt'), 'z', $Utf8)
            [IO.File]::WriteAllText((Join-Path $dirFixture 'beta.txt'), 'bb', $Utf8)
            [IO.File]::WriteAllText((Join-Path $dirFixture 'aardvark.txt'), 'aaa', $Utf8)
            [IO.File]::WriteAllText((Join-Path $dirFixture 'café.txt'), 'utf8', $Utf8)
            $dirRun = Invoke-Native $dirExe @() $dirFixture $CaseTimeoutSeconds
            $dirGot = $Utf8.GetBytes($dirRun.Stdout)
            $dirWant = $Utf8.GetBytes("aardvark.txt`t3`tf`nbeta.txt`t2`tf`ncafé.txt`t4`tf`nomega`t0`td`nzulu.txt`t1`tf`n`n")
            if ($dirRun.ExitCode -ne 0 -or -not (Test-ByteEqual $dirGot $dirWant)) {
                $breaks++; $breakList.Add("read_dir (exit $($dirRun.ExitCode), output '$($dirRun.Stdout.Trim())'): expected sorted names, sizes and kinds")
            } else {
                $ok++; $okList.Add('read_dir')
            }
        }
    }

    # O_DIRECTORY on a regular file is ENOTDIR even though the follow-up
    # FindFirstFileW(path\*) call reports ERROR_DIRECTORY.
    $readDirFileExe = Join-Path $Temp 'windows-read-dir-file-failure.exe'
    $readDirFileCompile = Invoke-Native $Seed0 @('compiler/seedc.sd', '--', 'tests/windows/read_dir_file_failure.sd', $readDirFileExe, 'windows') $Root $CompileTimeoutSeconds
    if ($readDirFileCompile.ExitCode -ne 0) {
        $breaks++; $breakList.Add("read_dir_file_failure (compile): $($readDirFileCompile.Stderr.Trim())")
    } else {
        $readDirFileHeaderErrors = @(Get-PeHeaderErrors $readDirFileExe)
        if ($readDirFileHeaderErrors.Count -gt 0) {
            $breaks++; $breakList.Add("read_dir_file_failure (PE header): $($readDirFileHeaderErrors -join '; ')")
        } else {
            $readDirFilePath = Join-Path $Temp 'read-dir-regular-file.txt'
            [IO.File]::WriteAllText($readDirFilePath, 'not a directory', $Utf8)
            $readDirFileRun = Invoke-Native $readDirFileExe @($readDirFilePath) $Temp $CaseTimeoutSeconds
            if ($readDirFileRun.ExitCode -ne 0 -or $readDirFileRun.Stdout -cne "not a directory`n") {
                $breaks++; $breakList.Add("read_dir_file_failure (exit $($readDirFileRun.ExitCode), stdout '$($readDirFileRun.Stdout.Replace("`n", '\\n'))'): expected ENOTDIR")
            } else {
                $ok++; $okList.Add('read_dir_file_failure')
            }
        }
    }

    # MultiByteToWideChar is bounded to the target's fixed UTF-16 path buffer.
    # A longer path must fail recoverably as ENAMETOOLONG, before CreateFileW.
    $longExe = Join-Path $Temp 'windows-long-path.exe'
    $longCompile = Invoke-Native $Seed0 @('compiler/seedc.sd', '--', 'tests/windows/long_path.sd', $longExe, 'windows') $Root $CompileTimeoutSeconds
    if ($longCompile.ExitCode -ne 0) {
        $breaks++; $breakList.Add("long_path (compile): $($longCompile.Stderr.Trim())")
    } else {
        $longHeaderErrors = @(Get-PeHeaderErrors $longExe)
        if ($longHeaderErrors.Count -gt 0) {
            $breaks++; $breakList.Add("long_path (PE header): $($longHeaderErrors -join '; ')")
        } else {
            $longDir = Join-Path $driveRoot 'run-long-path'
            [IO.Directory]::CreateDirectory($longDir) | Out-Null
            $longRun = Invoke-Native $longExe @() $longDir $CaseTimeoutSeconds
            $longBytes = $Utf8.GetBytes($longRun.Stdout)
            $longWant = $Utf8.GetBytes("refused`n0`n")
            if ($longRun.ExitCode -ne 0 -or -not (Test-ByteEqual $longBytes $longWant)) {
                $breaks++; $breakList.Add("long_path (exit $($longRun.ExitCode), stdout '$($longRun.Stdout.Trim())'): expected recoverable ENAMETOOLONG")
            } else {
                $ok++; $okList.Add('long_path')
            }
        }
    }

    # A buffer larger than the PE's 64 MiB static arena forces the Windows
    # allocator to reserve a region and commit additional 64 KiB chunks.
    $growthExe = Join-Path $Temp 'windows-arena-growth.exe'
    $growthCompile = Invoke-Native $Seed0 @('compiler/seedc.sd', '--', 'tests/windows/arena_growth.sd', $growthExe, 'windows') $Root $CompileTimeoutSeconds
    if ($growthCompile.ExitCode -ne 0) {
        $breaks++; $breakList.Add("arena_growth (compile): $($growthCompile.Stderr.Trim())")
    } else {
        $growthHeaderErrors = @(Get-PeHeaderErrors $growthExe)
        if ($growthHeaderErrors.Count -gt 0) {
            $breaks++; $breakList.Add("arena_growth (PE header): $($growthHeaderErrors -join '; ')")
        } else {
            $growthRun = Invoke-Native $growthExe @() $Temp $CaseTimeoutSeconds
            if ($growthRun.ExitCode -ne 0 -or $growthRun.Stdout -cne "42`n") {
                $breaks++; $breakList.Add("arena_growth (exit $($growthRun.ExitCode), stdout '$($growthRun.Stdout.Replace("`n", '\\n'))'): expected 42")
            } else {
                $ok++; $okList.Add('arena_growth')
            }
        }
    }

    # Lock the whole file from a second handle. CreateFileW allows the Seed
    # process to open it because sharing is permissive, but ReadFile must fail
    # with ERROR_LOCK_VIOLATION and surface a recoverable permission error.
    $readFailureExe = Join-Path $Temp 'windows-read-failure.exe'
    $readFailureCompile = Invoke-Native $Seed0 @('compiler/seedc.sd', '--', 'tests/windows/read_failure.sd', $readFailureExe, 'windows') $Root $CompileTimeoutSeconds
    if ($readFailureCompile.ExitCode -ne 0) {
        $breaks++; $breakList.Add("read_failure (compile): $($readFailureCompile.Stderr.Trim())")
    } else {
        $readFailureHeaderErrors = @(Get-PeHeaderErrors $readFailureExe)
        if ($readFailureHeaderErrors.Count -gt 0) {
            $breaks++; $breakList.Add("read_failure (PE header): $($readFailureHeaderErrors -join '; ')")
        } else {
            $readFailureDir = Join-Path $driveRoot 'run-read-failure'
            [IO.Directory]::CreateDirectory($readFailureDir) | Out-Null
            $readFailurePath = Join-Path $readFailureDir 'locked.txt'
            [IO.File]::WriteAllText($readFailurePath, 'locked', $Utf8)
            $readLock = $null
            try {
                $readLock = [IO.File]::Open($readFailurePath, [IO.FileMode]::Open, [IO.FileAccess]::ReadWrite, [IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete)
                $readLock.Lock(0, 6)
                $readFailureRun = Invoke-Native $readFailureExe @($readFailurePath) $readFailureDir $CaseTimeoutSeconds
                if ($readFailureRun.ExitCode -ne 0 -or $readFailureRun.Stdout -cne "ERR:permission denied`n") {
                    $breaks++; $breakList.Add("read_failure (exit $($readFailureRun.ExitCode), stdout '$($readFailureRun.Stdout.Replace("`n", '\\n'))'): expected recoverable permission error")
                } else {
                    $ok++; $okList.Add('read_failure')
                }
            } catch {
                $breaks++; $breakList.Add("read_failure (lock fixture): $($_.Exception.Message)")
            } finally {
                if ($null -ne $readLock) {
                    try { $readLock.Unlock(0, 6) } catch {}
                    $readLock.Dispose()
                }
            }
        }
    }

    # A deny-sharing handle makes CreateFileW return
    # ERROR_SHARING_VIOLATION, which the file-open adapter maps to EACCES.
    $openSharingExe = Join-Path $Temp 'windows-open-sharing-failure.exe'
    $openSharingCompile = Invoke-Native $Seed0 @('compiler/seedc.sd', '--', 'tests/windows/open_sharing_failure.sd', $openSharingExe, 'windows') $Root $CompileTimeoutSeconds
    if ($openSharingCompile.ExitCode -ne 0) {
        $breaks++; $breakList.Add("open_sharing_failure (compile): $($openSharingCompile.Stderr.Trim())")
    } else {
        $openSharingHeaderErrors = @(Get-PeHeaderErrors $openSharingExe)
        if ($openSharingHeaderErrors.Count -gt 0) {
            $breaks++; $breakList.Add("open_sharing_failure (PE header): $($openSharingHeaderErrors -join '; ')")
        } else {
            $openSharingPath = Join-Path $Temp 'open-sharing-locked.txt'
            [IO.File]::WriteAllText($openSharingPath, 'locked', $Utf8)
            $openSharingLock = $null
            try {
                $openSharingLock = [IO.File]::Open($openSharingPath, [IO.FileMode]::Open, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
                $openSharingRun = Invoke-Native $openSharingExe @($openSharingPath) $Temp $CaseTimeoutSeconds
                if ($openSharingRun.ExitCode -ne 0 -or $openSharingRun.Stdout -cne "permission denied`n") {
                    $breaks++; $breakList.Add("open_sharing_failure (exit $($openSharingRun.ExitCode), stdout '$($openSharingRun.Stdout.Replace("`n", '\\n'))'): expected EACCES from ERROR_SHARING_VIOLATION")
                } else {
                    $ok++; $okList.Add('open_sharing_failure')
                }
            } catch {
                $breaks++; $breakList.Add("open_sharing_failure (fixture): $($_.Exception.Message)")
            } finally {
                if ($null -ne $openSharingLock) { $openSharingLock.Dispose() }
            }
        }
    }

    # Closing a file clears its synthetic descriptor slot. A raw SYS_READ on
    # that stale slot reaches ReadFile(NULL), which must map ERROR_INVALID_HANDLE
    # to EBADF rather than the generic EIO fallback.
    $invalidHandleExe = Join-Path $Temp 'windows-invalid-handle-read.exe'
    $invalidHandleCompile = Invoke-Native $Seed0 @('compiler/seedc.sd', '--', 'tests/windows/invalid_handle_read.sd', $invalidHandleExe, 'windows') $Root $CompileTimeoutSeconds
    if ($invalidHandleCompile.ExitCode -ne 0) {
        $breaks++; $breakList.Add("invalid_handle_read (compile): $($invalidHandleCompile.Stderr.Trim())")
    } else {
        $invalidHandleHeaderErrors = @(Get-PeHeaderErrors $invalidHandleExe)
        if ($invalidHandleHeaderErrors.Count -gt 0) {
            $breaks++; $breakList.Add("invalid_handle_read (PE header): $($invalidHandleHeaderErrors -join '; ')")
        } else {
            $invalidHandlePath = Join-Path $Temp 'invalid-handle-read.txt'
            [IO.File]::WriteAllText($invalidHandlePath, 'stale', $Utf8)
            $invalidHandleRun = Invoke-Native $invalidHandleExe @($invalidHandlePath) $Temp $CaseTimeoutSeconds
            if ($invalidHandleRun.ExitCode -ne 0 -or $invalidHandleRun.Stdout -cne "42`n") {
                $breaks++; $breakList.Add("invalid_handle_read (exit $($invalidHandleRun.ExitCode), stdout '$($invalidHandleRun.Stdout.Replace("`n", '\\n'))'): expected EBADF mapping")
            } else {
                $ok++; $okList.Add('invalid_handle_read')
            }
        }
    }

    # Read-only file handles make WriteFile fail with ERROR_ACCESS_DENIED.
    # The runtime must capture GetLastError, return a negative errno to the
    # fatal wrapper and leave the original bytes untouched.
    $writeExe = Join-Path $Temp 'windows-write-failure.exe'
    $writeCompile = Invoke-Native $Seed0 @('compiler/seedc.sd', '--', 'tests/windows/write_failure.sd', $writeExe, 'windows') $Root $CompileTimeoutSeconds
    if ($writeCompile.ExitCode -ne 0) {
        $breaks++; $breakList.Add("write_failure (compile): $($writeCompile.Stderr.Trim())")
    } else {
        $writeHeaderErrors = @(Get-PeHeaderErrors $writeExe)
        if ($writeHeaderErrors.Count -gt 0) {
            $breaks++; $breakList.Add("write_failure (PE header): $($writeHeaderErrors -join '; ')")
        } else {
            $writeDir = Join-Path $driveRoot 'run-write-failure'
            [IO.Directory]::CreateDirectory($writeDir) | Out-Null
            $writeRun = Invoke-Native $writeExe @() $writeDir $CaseTimeoutSeconds
            $writeErr = $Utf8.GetBytes($writeRun.Stderr)
            $writeWant = $Utf8.GetBytes("seedc: I/O error or file too large`n")
            $fileBytes = [IO.File]::ReadAllBytes((Join-Path $writeDir 'write_failure.tmp'))
            $fileWant = $Utf8.GetBytes('seed')
            if ($writeRun.ExitCode -ne 1 -or -not (Test-ByteEqual $writeErr $writeWant) -or
                -not (Test-ByteEqual $fileBytes $fileWant)) {
                $breaks++; $breakList.Add("write_failure (exit $($writeRun.ExitCode), stderr '$($writeRun.Stderr.Trim())'): expected io error and unchanged file")
            } else {
                $ok++; $okList.Add('write_failure')
            }
        }
    }

    # Force the Windows loader to map a Seed PE with DYNAMIC_BASE, then inspect
    # the suspended thread's RIP. This proves the DIR64 relocations were applied
    # and that execution reached code inside the rebased image.
    $rebaseExe = Join-Path $Temp 'windows-rebase-hold.exe'
    $rebaseCompile = Invoke-Native $Seed0 @('compiler/seedc.sd', '--', 'tests/windows/rebase_hold.sd', $rebaseExe, 'windows') $Root $CompileTimeoutSeconds
    if ($rebaseCompile.ExitCode -ne 0) {
        $breaks++; $breakList.Add("rebase_loader (Seed compile): $($rebaseCompile.Stderr.Trim())")
    } else {
        $gccCommand = Get-Command gcc.exe -ErrorAction SilentlyContinue
        $gcc = if ($gccCommand) { $gccCommand.Source } else { $null }
        if (-not $gcc) {
            $breaks++; $breakList.Add('rebase_loader (gcc.exe not found)')
        } else {
            $probe = Join-Path $Temp 'rebase_loader.exe'
            $probeCompile = Invoke-Native $gcc @('-O2', '-Wall', '-Wextra', '-o', $probe, (Join-Path $Root 'tests/windows/rebase_loader.c')) $Root $CompileTimeoutSeconds
            if ($probeCompile.ExitCode -ne 0) {
                $breaks++; $breakList.Add("rebase_loader (probe compile): $($probeCompile.Stderr.Trim())")
            } else {
                $probeRun = Invoke-Native $probe @($rebaseExe) $Root 10
                if ($probeRun.ExitCode -ne 0) {
                    $breaks++; $breakList.Add("rebase_loader (exit $($probeRun.ExitCode)): $($probeRun.Stderr.Trim())")
                } else {
                    $ok++; $okList.Add('rebase_loader')
                }
            }
        }
    }

    # Exercise the PE import table across kernel32, ucrtbase, and a test DLL,
    # the Win64 register/stack argument ABI, pointer arguments, and CRT TLS
    # initialization for tasks that call native code.
    $ffiDir = Join-Path $Temp 'ffi'
    [IO.Directory]::CreateDirectory($ffiDir) | Out-Null
    $gccCommand = Get-Command gcc.exe -ErrorAction SilentlyContinue
    $gcc = if ($gccCommand) { $gccCommand.Source } else { $null }
    if (-not $gcc) {
        $breaks++; $breakList.Add('ffi (gcc.exe not found)')
    } else {
        $ffiDll = Join-Path $ffiDir 'seedffi.dll'
        $ffiDllBuild = Invoke-Native $gcc @('-shared', '-O2', '-o', $ffiDll, (Join-Path $Root 'tests/windows/ffi_native.c')) $Root $CompileTimeoutSeconds
        if ($ffiDllBuild.ExitCode -ne 0) {
            $breaks++; $breakList.Add("ffi (DLL compile): $($ffiDllBuild.Stderr.Trim())")
        } else {
            $ffiExe = Join-Path $ffiDir 'windows-ffi.exe'
            $ffiCompile = Invoke-Native $Seed0 @('compiler/seedc.sd', '--', 'tests/windows/ffi.sd', $ffiExe, 'windows') $Root $CompileTimeoutSeconds
            if ($ffiCompile.ExitCode -ne 0) {
                $breaks++; $breakList.Add("ffi (Seed compile): $($ffiCompile.Stderr.Trim())")
            } else {
                $ffiHeaderErrors = @(Get-PeHeaderErrors $ffiExe)
                if ($ffiHeaderErrors.Count -gt 0) {
                    $breaks++; $breakList.Add("ffi (PE header): $($ffiHeaderErrors -join '; ')")
                } else {
                    $ffiRun = Invoke-Native $ffiExe @() $ffiDir $CaseTimeoutSeconds
                    if ($ffiRun.ExitCode -ne 0 -or $ffiRun.Stdout -cne "42`n") {
                        $breaks++; $breakList.Add("ffi (exit $($ffiRun.ExitCode), stdout '$($ffiRun.Stdout.Replace("`n", '\\n'))'): expected native ABI and CRT TLS checks to print 42")
                    } else {
                        $ok++; $okList.Add('ffi')
                    }
                }
            }
        }
    }

    # A child task may close a uniquely transferred file descriptor.
    $taskCloseExe = Join-Path $Temp 'windows-task-close.exe'
    $taskCloseCompile = Invoke-Native $Seed0 @('compiler/seedc.sd', '--', 'tests/windows/task_close.sd', $taskCloseExe, 'windows') $Root $CompileTimeoutSeconds
    if ($taskCloseCompile.ExitCode -ne 0) {
        $breaks++; $breakList.Add("task_close (compile): $($taskCloseCompile.Stderr.Trim())")
    } else {
        $taskCloseDir = Join-Path $Temp 'task-close-run'
        [IO.Directory]::CreateDirectory($taskCloseDir) | Out-Null
        $taskCloseRun = Invoke-Native $taskCloseExe @() $taskCloseDir $CaseTimeoutSeconds
        if ($taskCloseRun.ExitCode -ne 0 -or $taskCloseRun.Stdout -cne "42`n" -or
            -not (Test-Path -LiteralPath (Join-Path $taskCloseDir 'task-close.txt'))) {
            $breaks++; $breakList.Add("task_close (exit $($taskCloseRun.ExitCode), stdout '$($taskCloseRun.Stdout.Replace("`n", '\\n'))'): expected the child to close its transferred file")
        } else {
            $ok++; $okList.Add('task_close')
        }
    }

    # Concurrent task-local file opens must allocate distinct synchronized
    # handle slots; each task writes a separate file and the parent verifies both.
    $taskFileIoExe = Join-Path $Temp 'windows-task-file-io.exe'
    $taskFileIoCompile = Invoke-Native $Seed0 @('compiler/seedc.sd', '--', 'tests/windows/task_file_io.sd', $taskFileIoExe, 'windows') $Root $CompileTimeoutSeconds
    if ($taskFileIoCompile.ExitCode -ne 0) {
        $breaks++; $breakList.Add("task_file_io (compile): $($taskFileIoCompile.Stderr.Trim())")
    } else {
        $taskFileIoDir = Join-Path $Temp 'task-file-io-run'
        [IO.Directory]::CreateDirectory($taskFileIoDir) | Out-Null
        $taskFileIoRun = Invoke-Native $taskFileIoExe @() $taskFileIoDir $CaseTimeoutSeconds
        $taskFileA = Join-Path $taskFileIoDir 'task-file-a.txt'
        $taskFileB = Join-Path $taskFileIoDir 'task-file-b.txt'
        $taskFileOwned = Join-Path $taskFileIoDir 'task-file-owned.txt'
        if ($taskFileIoRun.ExitCode -ne 0 -or $taskFileIoRun.Stdout -cne "42`n" -or
            -not (Test-Path -LiteralPath $taskFileA) -or -not (Test-Path -LiteralPath $taskFileB) -or
            -not (Test-Path -LiteralPath $taskFileOwned) -or
            [IO.File]::ReadAllText($taskFileA) -cne 'written by child' -or
            [IO.File]::ReadAllText($taskFileB) -cne 'written by child' -or
            [IO.File]::ReadAllText($taskFileOwned) -cne 'written through moved handle') {
            $breaks++; $breakList.Add("task_file_io (exit $($taskFileIoRun.ExitCode), stdout '$($taskFileIoRun.Stdout.Replace("`n", '\\n'))'): expected concurrent reads, writes, and transferred-handle ownership")
        } else {
            $ok++; $okList.Add('task_file_io')
        }
    }

    # Directory-search state and beneath path buffers must remain isolated
    # across tasks that open different directories and roots at the same time.
    $taskDirectoryExe = Join-Path $Temp 'windows-task-directory-services.exe'
    $taskDirectoryCompile = Invoke-Native $Seed0 @('compiler/seedc.sd', '--', 'tests/windows/task_directory_services.sd', $taskDirectoryExe, 'windows') $Root $CompileTimeoutSeconds
    if ($taskDirectoryCompile.ExitCode -ne 0) {
        $breaks++; $breakList.Add("task_directory_services (compile): $($taskDirectoryCompile.Stderr.Trim())")
    } else {
        $taskDirectoryDir = Join-Path $Temp 'task-directory-services-run'
        [IO.Directory]::CreateDirectory($taskDirectoryDir) | Out-Null
        foreach ($name in @('dir-a', 'dir-b', 'root-a', 'root-b')) {
            [IO.Directory]::CreateDirectory((Join-Path $taskDirectoryDir $name)) | Out-Null
        }
        [IO.File]::WriteAllText((Join-Path $taskDirectoryDir 'dir-a/a-only.txt'), 'A', $Utf8)
        [IO.File]::WriteAllText((Join-Path $taskDirectoryDir 'dir-b/b-only.txt'), 'B', $Utf8)
        [IO.File]::WriteAllText((Join-Path $taskDirectoryDir 'root-a/inside.txt'), 'beneath-a', $Utf8)
        [IO.File]::WriteAllText((Join-Path $taskDirectoryDir 'root-b/inside.txt'), 'beneath-b', $Utf8)
        $taskDirectoryRun = Invoke-Native $taskDirectoryExe @() $taskDirectoryDir $CaseTimeoutSeconds
        $listA = Join-Path $taskDirectoryDir 'list-a.txt'
        $listB = Join-Path $taskDirectoryDir 'list-b.txt'
        $beneathA = Join-Path $taskDirectoryDir 'beneath-a.txt'
        $beneathB = Join-Path $taskDirectoryDir 'beneath-b.txt'
        if ($taskDirectoryRun.ExitCode -ne 0 -or $taskDirectoryRun.Stdout -cne "42`n" -or
            -not (Test-Path -LiteralPath $listA) -or -not (Test-Path -LiteralPath $listB) -or
            -not (Test-Path -LiteralPath $beneathA) -or -not (Test-Path -LiteralPath $beneathB) -or
            -not ([IO.File]::ReadAllText($listA).Contains('a-only.txt')) -or
            [IO.File]::ReadAllText($listA).Contains('b-only.txt') -or
            -not ([IO.File]::ReadAllText($listB).Contains('b-only.txt')) -or
            [IO.File]::ReadAllText($listB).Contains('a-only.txt') -or
            [IO.File]::ReadAllText($beneathA) -cne 'beneath-a' -or
            [IO.File]::ReadAllText($beneathB) -cne 'beneath-b') {
            $breaks++; $breakList.Add("task_directory_services (exit $($taskDirectoryRun.ExitCode), stdout '$($taskDirectoryRun.Stdout.Replace("`n", '\\n'))'): expected isolated concurrent directory and beneath results")
        } else {
            $ok++; $okList.Add('task_directory_services')
        }
    }

    # net_random_u16 is independently backed by BCryptGenRandom on Windows.
    $randomExe = Join-Path $Temp 'windows-net-random.exe'
    $randomCompile = Invoke-Native $Seed0 @('compiler/seedc.sd', '--', 'tests/windows/net_random_u16.sd', $randomExe, 'windows') $Root $CompileTimeoutSeconds
    if ($randomCompile.ExitCode -ne 0) {
        $breaks++; $breakList.Add("net_random_u16 (compile): $($randomCompile.Stderr.Trim())")
    } else {
        $randomHeaderErrors = @(Get-PeHeaderErrors $randomExe)
        if ($randomHeaderErrors.Count -gt 0) {
            $breaks++; $breakList.Add("net_random_u16 (PE header): $($randomHeaderErrors -join '; ')")
        } else {
            $randomRun = Invoke-Native $randomExe @() $Temp $CaseTimeoutSeconds
            $randomText = $randomRun.Stdout.Trim()
            $randomValue = 0
            if ($randomRun.ExitCode -ne 0 -or
                -not [int]::TryParse($randomText, [ref]$randomValue) -or
                $randomValue -lt 0 -or $randomValue -gt 65535) {
                $breaks++; $breakList.Add("net_random_u16 (exit $($randomRun.ExitCode), stdout '$randomText'): expected a u16 value")
            } else {
                $ok++; $okList.Add('net_random_u16')
            }
        }
    }

    # Exercise the first Winsock socket slice end to end: IPv4 loopback listen,
    # connect, accept, send, recv through synthetic Seed descriptors, and close.
    $tcpExe = Join-Path $Temp 'windows-net-tcp.exe'
    $tcpCompile = Invoke-Native $Seed0 @('compiler/seedc.sd', '--', 'tests/windows/net_tcp.sd', $tcpExe, 'windows') $Root $CompileTimeoutSeconds
    if ($tcpCompile.ExitCode -ne 0) {
        $breaks++; $breakList.Add("net_tcp (compile): $($tcpCompile.Stderr.Trim())")
    } else {
        $tcpHeaderErrors = @(Get-PeHeaderErrors $tcpExe)
        if ($tcpHeaderErrors.Count -gt 0) {
            $breaks++; $breakList.Add("net_tcp (PE header): $($tcpHeaderErrors -join '; ')")
        } else {
            $tcpRun = Invoke-Native $tcpExe @() $Temp $CaseTimeoutSeconds
            if ($tcpRun.ExitCode -ne 0 -or $tcpRun.Stdout -cne "42`n") {
                $breaks++; $breakList.Add("net_tcp (exit $($tcpRun.ExitCode), stdout '$($tcpRun.Stdout.Replace("`n", '\\n'))'): expected the loopback payload check to print 42")
            } else {
                $ok++; $okList.Add('net_tcp')
            }
        }
    }

    # Two-argument IPv4 socket helpers and the generic write builtin share the
    # Winsock adapter with the one-argument loopback path.
    $tcpAddrExe = Join-Path $Temp 'windows-net-tcp-addr.exe'
    $tcpAddrCompile = Invoke-Native $Seed0 @('compiler/seedc.sd', '--', 'tests/windows/net_tcp_addr.sd', $tcpAddrExe, 'windows') $Root $CompileTimeoutSeconds
    if ($tcpAddrCompile.ExitCode -ne 0) {
        $breaks++; $breakList.Add("net_tcp_addr (compile): $($tcpAddrCompile.Stderr.Trim())")
    } else {
        $tcpAddrRun = Invoke-Native $tcpAddrExe @() $Temp $CaseTimeoutSeconds
        if ($tcpAddrRun.ExitCode -ne 0 -or $tcpAddrRun.Stdout -cne "42`n") {
            $breaks++; $breakList.Add("net_tcp_addr (exit $($tcpAddrRun.ExitCode), stdout '$($tcpAddrRun.Stdout.Replace("`n", '\\n'))'): expected the address-based payload check to print 42")
        } else {
            $ok++; $okList.Add('net_tcp_addr')
        }
    }

    # The two-listener worker helper must wake for a queued client and accept
    # it through the Windows nonblocking listener adapter.
    $acceptWaitExe = Join-Path $Temp 'windows-net-accept-wait.exe'
    $acceptWaitCompile = Invoke-Native $Seed0 @('compiler/seedc.sd', '--', 'tests/windows/net_accept_wait.sd', $acceptWaitExe, 'windows') $Root $CompileTimeoutSeconds
    if ($acceptWaitCompile.ExitCode -ne 0) {
        $breaks++; $breakList.Add("net_accept_wait (compile): $($acceptWaitCompile.Stderr.Trim())")
    } else {
        $acceptWaitRun = Invoke-Native $acceptWaitExe @() $Temp $CaseTimeoutSeconds
        if ($acceptWaitRun.ExitCode -ne 0 -or $acceptWaitRun.Stdout -cne "42`n") {
            $breaks++; $breakList.Add("net_accept_wait (exit $($acceptWaitRun.ExitCode), stdout '$($acceptWaitRun.Stdout.Replace("`n", '\\n'))'): expected the worker accept check to print 42")
        } else {
            $ok++; $okList.Add('net_accept_wait')
        }
    }

    # Duplicated synthetic descriptors share one native SOCKET. Closing the
    # original descriptor must leave the duplicate usable until its own close.
    $netDupExe = Join-Path $Temp 'windows-net-dup.exe'
    $netDupCompile = Invoke-Native $Seed0 @('compiler/seedc.sd', '--', 'tests/windows/net_dup.sd', $netDupExe, 'windows') $Root $CompileTimeoutSeconds
    if ($netDupCompile.ExitCode -ne 0) {
        $breaks++; $breakList.Add("net_dup (compile): $($netDupCompile.Stderr.Trim())")
    } else {
        $netDupRun = Invoke-Native $netDupExe @() $Temp $CaseTimeoutSeconds
        if ($netDupRun.ExitCode -ne 0 -or $netDupRun.Stdout -cne "42`n") {
            $breaks++; $breakList.Add("net_dup (exit $($netDupRun.ExitCode), stdout '$($netDupRun.Stdout.Replace("`n", '\\n'))'): expected the shared socket check to print 42")
        } else {
            $ok++; $okList.Add('net_dup')
        }
    }

    # Exercise native IPv6 loopback through the same synthetic descriptor table.
    $ipv6Exe = Join-Path $Temp 'windows-net-ipv6.exe'
    $ipv6Compile = Invoke-Native $Seed0 @('compiler/seedc.sd', '--', 'tests/windows/net_ipv6.sd', $ipv6Exe, 'windows') $Root $CompileTimeoutSeconds
    if ($ipv6Compile.ExitCode -ne 0) {
        $breaks++; $breakList.Add("net_ipv6 (compile): $($ipv6Compile.Stderr.Trim())")
    } else {
        $ipv6HeaderErrors = @(Get-PeHeaderErrors $ipv6Exe)
        if ($ipv6HeaderErrors.Count -gt 0) {
            $breaks++; $breakList.Add("net_ipv6 (PE header): $($ipv6HeaderErrors -join '; ')")
        } else {
            $ipv6Run = Invoke-Native $ipv6Exe @() $Temp $CaseTimeoutSeconds
            if ($ipv6Run.ExitCode -ne 0 -or $ipv6Run.Stdout -cne "42`n") {
                $breaks++; $breakList.Add("net_ipv6 (exit $($ipv6Run.ExitCode), stdout '$($ipv6Run.Stdout.Replace("`n", '\\n'))'): expected the IPv6 loopback payload check to print 42")
            } else {
                $ok++; $okList.Add('net_ipv6')
            }
        }
    }

    # Exercise the Seed UDP exchange wrappers against a one-shot Winsock peer.
    $gccCommand = Get-Command gcc.exe -ErrorAction SilentlyContinue
    $gcc = if ($gccCommand) { $gccCommand.Source } else { $null }
    if (-not $gcc) {
        $breaks++; $breakList.Add('net_udp (gcc.exe not found)')
    } else {
        $udpServer = Join-Path $Temp 'udp-echo.exe'
        $udpServerBuild = Invoke-Native $gcc @('-O2', '-Wall', '-Wextra', '-o', $udpServer, (Join-Path $Root 'tests/windows/udp_echo.c'), '-lws2_32') $Root $CompileTimeoutSeconds
        if ($udpServerBuild.ExitCode -ne 0) {
            $breaks++; $breakList.Add("net_udp (server compile): $($udpServerBuild.Stderr.Trim())")
        } else {
            foreach ($udpCase in @(
                @{ Name = 'net_udp'; Family = '4'; Port = '39274'; Source = 'net_udp.sd' },
                @{ Name = 'net_udp6'; Family = '6'; Port = '39275'; Source = 'net_udp6.sd' }
            )) {
                $udpExe = Join-Path $Temp ($udpCase.Name + '.exe')
                $udpCompile = Invoke-Native $Seed0 @('compiler/seedc.sd', '--', ('tests/windows/' + $udpCase.Source), $udpExe, 'windows') $Root $CompileTimeoutSeconds
                if ($udpCompile.ExitCode -ne 0) {
                    $breaks++; $breakList.Add("$($udpCase.Name) (compile): $($udpCompile.Stderr.Trim())")
                    continue
                }
                $readyFile = Join-Path $Temp ($udpCase.Name + '.ready')
                $serverInfo = [Diagnostics.ProcessStartInfo]::new()
                $serverInfo.FileName = $udpServer
                $serverInfo.WorkingDirectory = $Temp
                $serverInfo.UseShellExecute = $false
                $serverInfo.CreateNoWindow = $true
                foreach ($arg in @($udpCase.Family, $udpCase.Port, $readyFile)) { $serverInfo.ArgumentList.Add($arg) }
                $serverProcess = [Diagnostics.Process]::Start($serverInfo)
                try {
                    $readyDeadline = [DateTime]::UtcNow.AddSeconds(3)
                    while (-not (Test-Path -LiteralPath $readyFile) -and -not $serverProcess.HasExited -and [DateTime]::UtcNow -lt $readyDeadline) { Start-Sleep -Milliseconds 20 }
                    if (-not (Test-Path -LiteralPath $readyFile)) {
                        $breaks++; $breakList.Add("$($udpCase.Name) (server did not bind)")
                        continue
                    }
                    $udpRun = Invoke-Native $udpExe @() $Temp $CaseTimeoutSeconds
                    if ($udpRun.ExitCode -ne 0 -or $udpRun.Stdout -cne "42`n") {
                        $breaks++; $breakList.Add("$($udpCase.Name) (exit $($udpRun.ExitCode), stdout '$($udpRun.Stdout.Replace("`n", '\\n'))'): expected the UDP reply check to print 42")
                    } else {
                        $ok++; $okList.Add($udpCase.Name)
                    }
                } finally {
                    if (-not $serverProcess.HasExited) { Stop-Process -Id $serverProcess.Id -Force -ErrorAction SilentlyContinue }
                    $serverProcess.Dispose()
                    Remove-Item -LiteralPath $readyFile -Force -ErrorAction SilentlyContinue
                }
            }
        }
    }

    # A non-routable documentation-prefix IPv6 address must fail or time out
    # within the bounded connect interval, never block indefinitely.
    $connectTimeoutExe = Join-Path $Temp 'windows-net-connect-timeout.exe'
    $connectTimeoutCompile = Invoke-Native $Seed0 @('compiler/seedc.sd', '--', 'tests/windows/net_connect_timeout.sd', $connectTimeoutExe, 'windows') $Root $CompileTimeoutSeconds
    if ($connectTimeoutCompile.ExitCode -ne 0) {
        $breaks++; $breakList.Add("net_connect_timeout (compile): $($connectTimeoutCompile.Stderr.Trim())")
    } else {
        $connectTimeoutHeaderErrors = @(Get-PeHeaderErrors $connectTimeoutExe)
        if ($connectTimeoutHeaderErrors.Count -gt 0) {
            $breaks++; $breakList.Add("net_connect_timeout (PE header): $($connectTimeoutHeaderErrors -join '; ')")
        } else {
            $connectTimeoutRun = Invoke-Native $connectTimeoutExe @() $Temp ([Math]::Max($CaseTimeoutSeconds, 15))
            if ($connectTimeoutRun.ExitCode -ne 0 -or $connectTimeoutRun.Stdout -cne "42`n") {
                $breaks++; $breakList.Add("net_connect_timeout (exit $($connectTimeoutRun.ExitCode), stdout '$($connectTimeoutRun.Stdout.Replace("`n", '\\n'))'): expected bounded IPv6 connect failure to print 42")
            } else {
                $ok++; $okList.Add('net_connect_timeout')
            }
        }
    }

    # Generic Linux-specific syscall() calls compile on Windows as ENOSYS;
    # only the signal-control calls needed by the HTTP server are adapted.
    # The high-level crawler resolves localhost through the Windows hosts file.
    $webServerExe = Join-Path $Temp 'windows-web-crawl-server.exe'
    $webServerCompile = Invoke-Native $Seed0 @('compiler/seedc.sd', '--', 'tests/windows/web_crawl_server.sd', $webServerExe, 'windows') $Root $CompileTimeoutSeconds
    if ($webServerCompile.ExitCode -ne 0) {
        $breaks++; $breakList.Add("web_crawl_system_dns (server compile): $($webServerCompile.Stderr.Trim())")
    } else {
        $webClientExe = Join-Path $Temp 'windows-web-crawl-client.exe'
        $webClientCompile = Invoke-Native $Seed0 @('compiler/seedc.sd', '--', 'tests/windows/web_crawl_system_dns.sd', $webClientExe, 'windows') $Root $CompileTimeoutSeconds
        if ($webClientCompile.ExitCode -ne 0) {
            $breaks++; $breakList.Add("web_crawl_system_dns (client compile): $($webClientCompile.Stderr.Trim())")
        } else {
            $webReadyFile = Join-Path $Temp 'web-crawl.ready'
            $webServerInfo = [Diagnostics.ProcessStartInfo]::new()
            $webServerInfo.FileName = $webServerExe
            $webServerInfo.WorkingDirectory = $Temp
            $webServerInfo.UseShellExecute = $false
            $webServerInfo.CreateNoWindow = $true
            foreach ($arg in @('39276', $webReadyFile)) { $webServerInfo.ArgumentList.Add($arg) }
            $webServerProcess = [Diagnostics.Process]::Start($webServerInfo)
            try {
                $webReadyDeadline = [DateTime]::UtcNow.AddSeconds(5)
                while (-not (Test-Path -LiteralPath $webReadyFile) -and -not $webServerProcess.HasExited -and [DateTime]::UtcNow -lt $webReadyDeadline) { Start-Sleep -Milliseconds 25 }
                if (-not (Test-Path -LiteralPath $webReadyFile)) {
                    $breaks++; $breakList.Add('web_crawl_system_dns (server did not become ready)')
                } else {
                    $webClientRun = Invoke-Native $webClientExe @('39276') $Temp $CaseTimeoutSeconds
                    if ($webClientRun.ExitCode -ne 0 -or $webClientRun.Stdout -cne "42`n") {
                        $breaks++; $breakList.Add("web_crawl_system_dns (exit $($webClientRun.ExitCode), stdout '$($webClientRun.Stdout.Replace("`n", '\\n'))'): expected a successful localhost crawl")
                    } else {
                        $ok++; $okList.Add('web_crawl_system_dns')
                    }
                }
            } finally {
                if (-not $webServerProcess.HasExited) { Stop-Process -Id $webServerProcess.Id -Force -ErrorAction SilentlyContinue }
                $webServerProcess.Dispose()
                Remove-Item -LiteralPath $webReadyFile -Force -ErrorAction SilentlyContinue
            }
        }
    }

    # Verify the plain HTTP client and route server over the supported Winsock
    # descriptor adapter, independently of the HTTPS/OpenSSL fixtures.
    $httpServerExe = Join-Path $Temp 'windows-http-server.exe'
    $httpServerCompile = Invoke-Native $Seed0 @('compiler/seedc.sd', '--', 'tests/windows/http_server.sd', $httpServerExe, 'windows') $Root $CompileTimeoutSeconds
    $httpClientExe = Join-Path $Temp 'windows-http-client.exe'
    $httpClientCompile = Invoke-Native $Seed0 @('compiler/seedc.sd', '--', 'tests/windows/http_client.sd', $httpClientExe, 'windows') $Root $CompileTimeoutSeconds
    if ($httpServerCompile.ExitCode -ne 0 -or $httpClientCompile.ExitCode -ne 0) {
        $compileError = if ($httpServerCompile.ExitCode -ne 0) { $httpServerCompile.Stderr.Trim() } else { $httpClientCompile.Stderr.Trim() }
        $breaks++; $breakList.Add("http_windows (Seed compile): $compileError")
    } else {
        $httpReady = Join-Path $Temp 'http.ready'
        $httpServerInfo = [Diagnostics.ProcessStartInfo]::new()
        $httpServerInfo.FileName = $httpServerExe
        $httpServerInfo.WorkingDirectory = $Temp
        $httpServerInfo.UseShellExecute = $false
        $httpServerInfo.CreateNoWindow = $true
        foreach ($arg in @('39278', $httpReady)) { $httpServerInfo.ArgumentList.Add($arg) }
        $httpServerProcess = [Diagnostics.Process]::Start($httpServerInfo)
        try {
            $httpReadyDeadline = [DateTime]::UtcNow.AddSeconds(5)
            while (-not (Test-Path -LiteralPath $httpReady) -and -not $httpServerProcess.HasExited -and [DateTime]::UtcNow -lt $httpReadyDeadline) { Start-Sleep -Milliseconds 25 }
            if (-not (Test-Path -LiteralPath $httpReady)) {
                $breaks++; $breakList.Add('http_windows (Seed server did not become ready)')
            } else {
                $httpRun = Invoke-Native $httpClientExe @('39278') $Temp $CaseTimeoutSeconds
                $httpServerProcess.WaitForExit($CaseTimeoutSeconds * 1000) | Out-Null
                if ($httpRun.ExitCode -ne 0 -or $httpRun.Stdout -cne "42`n" -or -not $httpServerProcess.HasExited -or $httpServerProcess.ExitCode -ne 0) {
                    $breaks++; $breakList.Add("http_windows (client exit $($httpRun.ExitCode), stdout '$($httpRun.Stdout.Replace("`n", '\\n'))', server exit $($httpServerProcess.ExitCode)): expected one successful HTTP request and response")
                } else {
                    $ok++; $okList.Add('http_windows')
                }
            }
        } finally {
            if (-not $httpServerProcess.HasExited) { Stop-Process -Id $httpServerProcess.Id -Force -ErrorAction SilentlyContinue }
            $httpServerProcess.Dispose()
            Remove-Item -LiteralPath $httpReady -Force -ErrorAction SilentlyContinue
        }
    }

    # Windows system DNS files are adapted from the native hosts file and
    # adapter resolver configuration. localhost must resolve from hosts.
    $systemDnsExe = Join-Path $Temp 'windows-system-dns.exe'
    $systemDnsCompile = Invoke-Native $Seed0 @('compiler/seedc.sd', '--', 'tests/windows/system_dns_config.sd', $systemDnsExe, 'windows') $Root $CompileTimeoutSeconds
    if ($systemDnsCompile.ExitCode -ne 0) {
        $breaks++; $breakList.Add("system_dns (compile): $($systemDnsCompile.Stderr.Trim())")
    } else {
        $systemDnsHeaderErrors = @(Get-PeHeaderErrors $systemDnsExe)
        if ($systemDnsHeaderErrors.Count -gt 0) {
            $breaks++; $breakList.Add("system_dns (PE header): $($systemDnsHeaderErrors -join '; ')")
        } else {
            $systemDnsRun = Invoke-Native $systemDnsExe @() $Temp $CaseTimeoutSeconds
            if ($systemDnsRun.ExitCode -ne 0 -or $systemDnsRun.Stdout -cne "42`n") {
                $breaks++; $breakList.Add("system_dns (exit $($systemDnsRun.ExitCode), stdout '$($systemDnsRun.Stdout.Replace("`n", '\\n'))'): expected hosts and resolver configuration checks to pass")
            } else {
                $ok++; $okList.Add('system_dns')
            }
        }
    }

    # Exercise Win64 FFI against the OpenSSL 3 DLLs with a locally trusted
    # certificate. Git for Windows supplies the CLI and runtime DLLs.
    $gitCommand = Get-Command git.exe -ErrorAction SilentlyContinue
    $gitExe = if ($gitCommand) { $gitCommand.Source } else { $null }
    $gitRoot = if ($gitExe) { Split-Path (Split-Path $gitExe -Parent) -Parent } else { '' }
    $openssl = if ($gitRoot) { Join-Path $gitRoot 'mingw64/bin/openssl.exe' } else { '' }
    if (-not $openssl -or -not (Test-Path -LiteralPath $openssl)) {
        $opensslCommand = Get-Command openssl.exe -ErrorAction SilentlyContinue
        if ($opensslCommand) { $openssl = $opensslCommand.Source }
    }
    if (-not $openssl -or -not (Test-Path -LiteralPath $openssl)) {
        $breaks++; $breakList.Add('openssl_tls (OpenSSL 3 CLI not found)')
    } else {
        $tlsDir = Join-Path $Temp 'openssl-tls'
        [IO.Directory]::CreateDirectory($tlsDir) | Out-Null
        $opensslBin = Split-Path $openssl -Parent
        foreach ($dllName in @('libssl-3-x64.dll', 'libcrypto-3-x64.dll')) {
            $dllPath = Join-Path $opensslBin $dllName
            if (-not (Test-Path -LiteralPath $dllPath)) {
                $breaks++; $breakList.Add("openssl_tls ($dllName not found)")
            } else {
                Copy-Item -LiteralPath $dllPath -Destination $tlsDir -Force
            }
        }
        if ($breaks -eq 0) {
            $tlsCert = Invoke-Native $openssl @('req', '-x509', '-newkey', 'rsa:2048', '-nodes', '-keyout', (Join-Path $tlsDir 'ca.key'), '-out', (Join-Path $tlsDir 'ca.pem'), '-days', '2', '-subj', '/CN=Seed Test CA', '-addext', 'basicConstraints=critical,CA:TRUE', '-addext', 'keyUsage=critical,keyCertSign,cRLSign') $tlsDir $CompileTimeoutSeconds
            if ($tlsCert.ExitCode -ne 0) {
                $breaks++; $breakList.Add("openssl_tls (CA generation): $($tlsCert.Stderr.Trim())")
            } else {
                $tlsKey = Invoke-Native $openssl @('req', '-newkey', 'rsa:2048', '-nodes', '-keyout', (Join-Path $tlsDir 'server.key'), '-out', (Join-Path $tlsDir 'server.csr'), '-subj', '/CN=localhost') $tlsDir $CompileTimeoutSeconds
                $tlsExt = "subjectAltName=DNS:localhost,IP:127.0.0.1`nextendedKeyUsage=serverAuth`nkeyUsage=digitalSignature,keyEncipherment"
                [IO.File]::WriteAllText((Join-Path $tlsDir 'server.ext'), $tlsExt, $Utf8)
                if ($tlsKey.ExitCode -ne 0) {
                    $breaks++; $breakList.Add("openssl_tls (server key generation): $($tlsKey.Stderr.Trim())")
                } else {
                    $tlsSign = Invoke-Native $openssl @('x509', '-req', '-in', (Join-Path $tlsDir 'server.csr'), '-CA', (Join-Path $tlsDir 'ca.pem'), '-CAkey', (Join-Path $tlsDir 'ca.key'), '-CAcreateserial', '-out', (Join-Path $tlsDir 'server.pem'), '-days', '2', '-extfile', (Join-Path $tlsDir 'server.ext')) $tlsDir $CompileTimeoutSeconds
                    if ($tlsSign.ExitCode -ne 0) {
                        $breaks++; $breakList.Add("openssl_tls (server certificate): $($tlsSign.Stderr.Trim())")
                    } else {
                        $otherCa = Invoke-Native $openssl @('req', '-x509', '-newkey', 'rsa:2048', '-nodes', '-keyout', (Join-Path $tlsDir 'other-ca.key'), '-out', (Join-Path $tlsDir 'other-ca.pem'), '-days', '2', '-subj', '/CN=Other Test CA', '-addext', 'basicConstraints=critical,CA:TRUE', '-addext', 'keyUsage=critical,keyCertSign,cRLSign') $tlsDir $CompileTimeoutSeconds
                        if ($otherCa.ExitCode -ne 0) {
                            $breaks++; $breakList.Add("http_tls_windows (untrusted CA generation): $($otherCa.Stderr.Trim())")
                        }
                        $tlsExe = Join-Path $tlsDir 'openssl-tls.exe'
                        $tlsCompile = Invoke-Native $Seed0 @('compiler/seedc.sd', '--', 'tests/windows/openssl_tls.sd', $tlsExe, 'windows') $Root $CompileTimeoutSeconds
                        if ($tlsCompile.ExitCode -ne 0) {
                            $breaks++; $breakList.Add("openssl_tls (Seed compile): $($tlsCompile.Stderr.Trim())")
                        } else {
                            $tlsServerInfo = [Diagnostics.ProcessStartInfo]::new()
                            $tlsServerInfo.FileName = $openssl
                            $tlsServerInfo.WorkingDirectory = $tlsDir
                            $tlsServerInfo.UseShellExecute = $false
                            $tlsServerInfo.CreateNoWindow = $true
                            $tlsServerInfo.RedirectStandardOutput = $true
                            $tlsServerInfo.RedirectStandardError = $true
                            foreach ($arg in @('s_server', '-accept', '127.0.0.1:39277', '-cert', (Join-Path $tlsDir 'server.pem'), '-key', (Join-Path $tlsDir 'server.key'), '-WWW', '-quiet', '-naccept', '1')) { $tlsServerInfo.ArgumentList.Add($arg) }
                            $tlsServerProcess = [Diagnostics.Process]::Start($tlsServerInfo)
                            $tlsServerStdout = $tlsServerProcess.StandardOutput.ReadToEndAsync()
                            $tlsServerStderr = $tlsServerProcess.StandardError.ReadToEndAsync()
                            try {
                                Start-Sleep -Milliseconds 300
                                $tlsRun = Invoke-Native $tlsExe @('39277', (Join-Path $tlsDir 'ca.pem')) $tlsDir $CaseTimeoutSeconds
                                if ($tlsRun.ExitCode -ne 0 -or $tlsRun.Stdout -cne "42`n") {
                                    $breaks++; $breakList.Add("openssl_tls (exit $($tlsRun.ExitCode), stdout '$($tlsRun.Stdout.Replace("`n", '\\n'))', stderr '$($tlsRun.Stderr.Trim())'): expected verified TLS handshake and HTTP response")
                                } else {
                                    $ok++; $okList.Add('openssl_tls')
                                }
                            } finally {
                                if (-not $tlsServerProcess.HasExited) { Stop-Process -Id $tlsServerProcess.Id -Force -ErrorAction SilentlyContinue }
                                $tlsServerProcess.Dispose()
                                $null = $tlsServerStdout.GetAwaiter().GetResult()
                                $null = $tlsServerStderr.GetAwaiter().GetResult()
                            }

                            $httpsServerExe = Join-Path $tlsDir 'seed-https-server.exe'
                            $httpsServerCompile = Invoke-Native $Seed0 @('compiler/seedc.sd', '--', 'tests/windows/http_tls_server.sd', $httpsServerExe, 'windows') $Root $CompileTimeoutSeconds
                            $httpsClientExe = Join-Path $tlsDir 'seed-https-client.exe'
                            $httpsClientCompile = Invoke-Native $Seed0 @('compiler/seedc.sd', '--', 'tests/windows/http_tls_client.sd', $httpsClientExe, 'windows') $Root $CompileTimeoutSeconds
                            if ($httpsServerCompile.ExitCode -ne 0 -or $httpsClientCompile.ExitCode -ne 0) {
                                $compileError = if ($httpsServerCompile.ExitCode -ne 0) { $httpsServerCompile.Stderr.Trim() } else { $httpsClientCompile.Stderr.Trim() }
                                $breaks++; $breakList.Add("http_tls_windows (Seed compile): $compileError")
                            } else {
                                $httpsReady = Join-Path $tlsDir 'seed-https.ready'
                                $httpsServerInfo = [Diagnostics.ProcessStartInfo]::new()
                                $httpsServerInfo.FileName = $httpsServerExe
                                $httpsServerInfo.WorkingDirectory = $tlsDir
                                $httpsServerInfo.UseShellExecute = $false
                                $httpsServerInfo.CreateNoWindow = $true
                                $httpsServerInfo.RedirectStandardOutput = $true
                                $httpsServerInfo.RedirectStandardError = $true
                                foreach ($arg in @('39279', (Join-Path $tlsDir 'server.pem'), (Join-Path $tlsDir 'server.key'), $httpsReady)) { $httpsServerInfo.ArgumentList.Add($arg) }
                                $httpsServerProcess = [Diagnostics.Process]::Start($httpsServerInfo)
                                $httpsServerStdout = $httpsServerProcess.StandardOutput.ReadToEndAsync()
                                $httpsServerStderr = $httpsServerProcess.StandardError.ReadToEndAsync()
                                try {
                                    $httpsReadyDeadline = [DateTime]::UtcNow.AddSeconds(5)
                                    while (-not (Test-Path -LiteralPath $httpsReady) -and -not $httpsServerProcess.HasExited -and [DateTime]::UtcNow -lt $httpsReadyDeadline) { Start-Sleep -Milliseconds 25 }
                                    if (-not (Test-Path -LiteralPath $httpsReady)) {
                                        $breaks++; $breakList.Add('http_tls_windows (Seed server did not become ready)')
                                    } else {
                                        $httpsRun = Invoke-Native $httpsClientExe @('39279', (Join-Path $tlsDir 'ca.pem'), (Join-Path $tlsDir 'other-ca.pem')) $tlsDir $CaseTimeoutSeconds
                                        if ($httpsRun.ExitCode -ne 0 -or $httpsRun.Stdout -cne "42`n") {
                                            $breaks++; $breakList.Add("http_tls_windows (client exit $($httpsRun.ExitCode), stdout '$($httpsRun.Stdout.Replace("`n", '\\n'))', stderr '$($httpsRun.Stderr.Trim())'): expected a trusted exchange and rejection of an untrusted CA and hostname mismatch")
                                        } else {
                                            $ok++; $okList.Add('http_tls_windows')
                                        }
                                    }
                                } finally {
                                    if (-not $httpsServerProcess.HasExited) { Stop-Process -Id $httpsServerProcess.Id -Force -ErrorAction SilentlyContinue }
                                    $httpsServerProcess.Dispose()
                                    $null = $httpsServerStdout.GetAwaiter().GetResult()
                                    $null = $httpsServerStderr.GetAwaiter().GetResult()
                                    Remove-Item -LiteralPath $httpsReady -Force -ErrorAction SilentlyContinue
                                }

                                $httpsPoolServerExe = Join-Path $tlsDir 'seed-https-pool-server.exe'
                                $httpsPoolServerCompile = Invoke-Native $Seed0 @('compiler/seedc.sd', '--', 'tests/windows/http_tls_concurrent_server.sd', $httpsPoolServerExe, 'windows') $Root $CompileTimeoutSeconds
                                $httpsPoolClientExe = Join-Path $tlsDir 'seed-https-pool-client.exe'
                                $httpsPoolClientCompile = Invoke-Native $Seed0 @('compiler/seedc.sd', '--', 'tests/windows/http_tls_concurrent_client.sd', $httpsPoolClientExe, 'windows') $Root $CompileTimeoutSeconds
                                if ($httpsPoolServerCompile.ExitCode -ne 0 -or $httpsPoolClientCompile.ExitCode -ne 0) {
                                    $compileError = if ($httpsPoolServerCompile.ExitCode -ne 0) { $httpsPoolServerCompile.Stderr.Trim() } else { $httpsPoolClientCompile.Stderr.Trim() }
                                    $breaks++; $breakList.Add("http_tls_concurrent (Seed compile): $compileError")
                                } else {
                                    $httpsPoolReady = Join-Path $tlsDir 'seed-https-pool.ready'
                                    $httpsPoolServerInfo = [Diagnostics.ProcessStartInfo]::new()
                                    $httpsPoolServerInfo.FileName = $httpsPoolServerExe
                                    $httpsPoolServerInfo.WorkingDirectory = $tlsDir
                                    $httpsPoolServerInfo.UseShellExecute = $false
                                    $httpsPoolServerInfo.CreateNoWindow = $true
                                    $httpsPoolServerInfo.RedirectStandardOutput = $true
                                    $httpsPoolServerInfo.RedirectStandardError = $true
                                    foreach ($arg in @('39280', (Join-Path $tlsDir 'server.pem'), (Join-Path $tlsDir 'server.key'), $httpsPoolReady)) { $httpsPoolServerInfo.ArgumentList.Add($arg) }
                                    $httpsPoolServerProcess = [Diagnostics.Process]::Start($httpsPoolServerInfo)
                                    $httpsPoolServerStdout = $httpsPoolServerProcess.StandardOutput.ReadToEndAsync()
                                    $httpsPoolServerStderr = $httpsPoolServerProcess.StandardError.ReadToEndAsync()
                                    try {
                                        $httpsPoolReadyDeadline = [DateTime]::UtcNow.AddSeconds(5)
                                        while (-not (Test-Path -LiteralPath $httpsPoolReady) -and -not $httpsPoolServerProcess.HasExited -and [DateTime]::UtcNow -lt $httpsPoolReadyDeadline) { Start-Sleep -Milliseconds 25 }
                                        if (-not (Test-Path -LiteralPath $httpsPoolReady)) {
                                            $breaks++; $breakList.Add('http_tls_concurrent (Seed server did not become ready)')
                                        } else {
                                            $httpsPoolRun = Invoke-Native $httpsPoolClientExe @('39280', (Join-Path $tlsDir 'ca.pem')) $tlsDir $CaseTimeoutSeconds
                                            if ($httpsPoolRun.ExitCode -ne 0 -or $httpsPoolRun.Stdout -cne "42`n") {
                                                $breaks++; $breakList.Add("http_tls_concurrent (client exit $($httpsPoolRun.ExitCode), stdout '$($httpsPoolRun.Stdout.Replace("`n", '\\n'))', stderr '$($httpsPoolRun.Stderr.Trim())'): expected two concurrent trusted HTTPS exchanges")
                                            } else {
                                                $ok++; $okList.Add('http_tls_concurrent')
                                            }
                                        }
                                    } finally {
                                        if (-not $httpsPoolServerProcess.HasExited) { Stop-Process -Id $httpsPoolServerProcess.Id -Force -ErrorAction SilentlyContinue }
                                        $httpsPoolServerProcess.Dispose()
                                        $null = $httpsPoolServerStdout.GetAwaiter().GetResult()
                                        $null = $httpsPoolServerStderr.GetAwaiter().GetResult()
                                        Remove-Item -LiteralPath $httpsPoolReady -Force -ErrorAction SilentlyContinue
                                    }
                                }

                                $httpsRedirectServerExe = Join-Path $tlsDir 'seed-https-redirect-server.exe'
                                $httpsRedirectServerCompile = Invoke-Native $Seed0 @('compiler/seedc.sd', '--', 'tests/windows/http_tls_redirect_server.sd', $httpsRedirectServerExe, 'windows') $Root $CompileTimeoutSeconds
                                $httpsRedirectClientExe = Join-Path $tlsDir 'seed-https-redirect-client.exe'
                                $httpsRedirectClientCompile = Invoke-Native $Seed0 @('compiler/seedc.sd', '--', 'tests/windows/http_tls_redirect_client.sd', $httpsRedirectClientExe, 'windows') $Root $CompileTimeoutSeconds
                                if ($httpsRedirectServerCompile.ExitCode -ne 0 -or $httpsRedirectClientCompile.ExitCode -ne 0) {
                                    $compileError = if ($httpsRedirectServerCompile.ExitCode -ne 0) { $httpsRedirectServerCompile.Stderr.Trim() } else { $httpsRedirectClientCompile.Stderr.Trim() }
                                    $breaks++; $breakList.Add("http_tls_redirect (Seed compile): $compileError")
                                } else {
                                    $httpsRedirectReady = Join-Path $tlsDir 'seed-https-redirect.ready'
                                    $httpsRedirectServerInfo = [Diagnostics.ProcessStartInfo]::new()
                                    $httpsRedirectServerInfo.FileName = $httpsRedirectServerExe
                                    $httpsRedirectServerInfo.WorkingDirectory = $tlsDir
                                    $httpsRedirectServerInfo.UseShellExecute = $false
                                    $httpsRedirectServerInfo.CreateNoWindow = $true
                                    $httpsRedirectServerInfo.RedirectStandardOutput = $true
                                    $httpsRedirectServerInfo.RedirectStandardError = $true
                                    foreach ($arg in @('39281', (Join-Path $tlsDir 'server.pem'), (Join-Path $tlsDir 'server.key'), $httpsRedirectReady)) { $httpsRedirectServerInfo.ArgumentList.Add($arg) }
                                    $httpsRedirectServerProcess = [Diagnostics.Process]::Start($httpsRedirectServerInfo)
                                    $httpsRedirectServerStdout = $httpsRedirectServerProcess.StandardOutput.ReadToEndAsync()
                                    $httpsRedirectServerStderr = $httpsRedirectServerProcess.StandardError.ReadToEndAsync()
                                    try {
                                        $httpsRedirectReadyDeadline = [DateTime]::UtcNow.AddSeconds(5)
                                        while (-not (Test-Path -LiteralPath $httpsRedirectReady) -and -not $httpsRedirectServerProcess.HasExited -and [DateTime]::UtcNow -lt $httpsRedirectReadyDeadline) { Start-Sleep -Milliseconds 25 }
                                        if (-not (Test-Path -LiteralPath $httpsRedirectReady)) {
                                            $breaks++; $breakList.Add('http_tls_redirect (Seed server did not become ready)')
                                        } else {
                                            $httpsRedirectRun = Invoke-Native $httpsRedirectClientExe @('39281', (Join-Path $tlsDir 'ca.pem')) $tlsDir $CaseTimeoutSeconds
                                            $httpsRedirectServerProcess.WaitForExit($CaseTimeoutSeconds * 1000) | Out-Null
                                            if ($httpsRedirectRun.ExitCode -ne 0 -or $httpsRedirectRun.Stdout -cne "42`n" -or -not $httpsRedirectServerProcess.HasExited -or $httpsRedirectServerProcess.ExitCode -ne 0) {
                                                $breaks++; $breakList.Add("http_tls_redirect (client exit $($httpsRedirectRun.ExitCode), stdout '$($httpsRedirectRun.Stdout.Replace("`n", '\\n'))', server exit $($httpsRedirectServerProcess.ExitCode), stderr '$($httpsRedirectRun.Stderr.Trim()) / $($httpsRedirectServerStderr.Result.Trim())'): expected relative redirect following and redirect limit enforcement")
                                            } else {
                                                $ok++; $okList.Add('http_tls_redirect')
                                            }
                                        }
                                    } finally {
                                        if (-not $httpsRedirectServerProcess.HasExited) { Stop-Process -Id $httpsRedirectServerProcess.Id -Force -ErrorAction SilentlyContinue }
                                        $httpsRedirectServerProcess.Dispose()
                                        $null = $httpsRedirectServerStdout.GetAwaiter().GetResult()
                                        $null = $httpsRedirectServerStderr.GetAwaiter().GetResult()
                                        Remove-Item -LiteralPath $httpsRedirectReady -Force -ErrorAction SilentlyContinue
                                    }
                                }

                                $httpsTimeoutServerExe = Join-Path $tlsDir 'seed-https-timeout-server.exe'
                                $httpsTimeoutServerCompile = Invoke-Native $Seed0 @('compiler/seedc.sd', '--', 'tests/windows/http_tls_timeout_server.sd', $httpsTimeoutServerExe, 'windows') $Root $CompileTimeoutSeconds
                                if ($httpsTimeoutServerCompile.ExitCode -ne 0) {
                                    $breaks++; $breakList.Add("http_tls_timeout (Seed compile): $($httpsTimeoutServerCompile.Stderr.Trim())")
                                } else {
                                    $httpsTimeoutResult = Join-Path $tlsDir 'seed-https-timeout.result'
                                    $httpsTimeoutServerInfo = [Diagnostics.ProcessStartInfo]::new()
                                    $httpsTimeoutServerInfo.FileName = $httpsTimeoutServerExe
                                    $httpsTimeoutServerInfo.WorkingDirectory = $tlsDir
                                    $httpsTimeoutServerInfo.UseShellExecute = $false
                                    $httpsTimeoutServerInfo.CreateNoWindow = $true
                                    $httpsTimeoutServerInfo.RedirectStandardOutput = $true
                                    $httpsTimeoutServerInfo.RedirectStandardError = $true
                                    foreach ($arg in @('39282', (Join-Path $tlsDir 'server.pem'), (Join-Path $tlsDir 'server.key'), $httpsTimeoutResult)) { $httpsTimeoutServerInfo.ArgumentList.Add($arg) }
                                    $httpsTimeoutServerProcess = [Diagnostics.Process]::Start($httpsTimeoutServerInfo)
                                    $httpsTimeoutServerStdout = $httpsTimeoutServerProcess.StandardOutput.ReadToEndAsync()
                                    $httpsTimeoutServerStderr = $httpsTimeoutServerProcess.StandardError.ReadToEndAsync()
                                    $httpsTimeoutClientProcess = $null
                                    try {
                                        $httpsTimeoutReadyDeadline = [DateTime]::UtcNow.AddSeconds(5)
                                        while ((-not (Test-Path -LiteralPath $httpsTimeoutResult) -or (Get-Content -Raw $httpsTimeoutResult) -ne 'ready') -and -not $httpsTimeoutServerProcess.HasExited -and [DateTime]::UtcNow -lt $httpsTimeoutReadyDeadline) { Start-Sleep -Milliseconds 25 }
                                        if (-not $httpsTimeoutServerProcess.HasExited -and (Get-Content -Raw $httpsTimeoutResult) -eq 'ready') {
                                            $httpsTimeoutClientInfo = [Diagnostics.ProcessStartInfo]::new()
                                            $httpsTimeoutClientInfo.FileName = $openssl
                                            $httpsTimeoutClientInfo.WorkingDirectory = $tlsDir
                                            $httpsTimeoutClientInfo.UseShellExecute = $false
                                            $httpsTimeoutClientInfo.CreateNoWindow = $true
                                            $httpsTimeoutClientInfo.RedirectStandardInput = $true
                                            $httpsTimeoutClientInfo.RedirectStandardOutput = $true
                                            $httpsTimeoutClientInfo.RedirectStandardError = $true
                                            foreach ($arg in @('s_client', '-connect', '127.0.0.1:39282', '-servername', 'localhost', '-CAfile', (Join-Path $tlsDir 'ca.pem'), '-quiet')) { $httpsTimeoutClientInfo.ArgumentList.Add($arg) }
                                            $httpsTimeoutClientProcess = [Diagnostics.Process]::Start($httpsTimeoutClientInfo)
                                            $httpsTimeoutClientStdout = $httpsTimeoutClientProcess.StandardOutput.ReadToEndAsync()
                                            $httpsTimeoutClientStderr = $httpsTimeoutClientProcess.StandardError.ReadToEndAsync()
                                            $httpsTimeoutServerProcess.WaitForExit($CaseTimeoutSeconds * 1000) | Out-Null
                                            if (-not $httpsTimeoutServerProcess.HasExited) {
                                                $breaks++; $breakList.Add('http_tls_timeout (server did not enforce request deadline)')
                                            } else {
                                                if (-not $httpsTimeoutClientProcess.WaitForExit(3000)) { $httpsTimeoutClientProcess.StandardInput.Close(); $httpsTimeoutClientProcess.WaitForExit(1000) | Out-Null }
                                                $timeoutMarker = Get-Content -Raw $httpsTimeoutResult
                                                $timeoutOutput = $httpsTimeoutClientStdout.GetAwaiter().GetResult()
                                                if ($httpsTimeoutServerProcess.ExitCode -ne 0 -or $timeoutMarker -notmatch '^timed-out:' -or $timeoutOutput -notmatch '408 Request Timeout') {
                                                    $breaks++; $breakList.Add("http_tls_timeout (server exit $($httpsTimeoutServerProcess.ExitCode), marker '$timeoutMarker', client output '$($timeoutOutput.Replace("`n", '\\n'))', server stderr '$($httpsTimeoutServerStderr.Result.Trim())')")
                                                } else {
                                                    $ok++; $okList.Add('http_tls_timeout')
                                                }
                                            }
                                        } else {
                                            $breaks++; $breakList.Add('http_tls_timeout (Seed server did not become ready)')
                                        }
                                    } finally {
                                        if ($httpsTimeoutClientProcess) {
                                            if (-not $httpsTimeoutClientProcess.HasExited) { Stop-Process -Id $httpsTimeoutClientProcess.Id -Force -ErrorAction SilentlyContinue }
                                            $httpsTimeoutClientProcess.Dispose()
                                            $null = $httpsTimeoutClientStdout.GetAwaiter().GetResult()
                                            $null = $httpsTimeoutClientStderr.GetAwaiter().GetResult()
                                        }
                                        if (-not $httpsTimeoutServerProcess.HasExited) { Stop-Process -Id $httpsTimeoutServerProcess.Id -Force -ErrorAction SilentlyContinue }
                                        $httpsTimeoutServerProcess.Dispose()
                                        $null = $httpsTimeoutServerStdout.GetAwaiter().GetResult()
                                        $null = $httpsTimeoutServerStderr.GetAwaiter().GetResult()
                                        Remove-Item -LiteralPath $httpsTimeoutResult -Force -ErrorAction SilentlyContinue
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    $syscallExe = Join-Path $Temp 'windows-syscall-unsupported.exe'
    $syscallCompile = Invoke-Native $Seed0 @('compiler/seedc.sd', '--', 'tests/windows/syscall_unsupported.sd', $syscallExe, 'windows') $Root $CompileTimeoutSeconds
    if ($syscallCompile.ExitCode -ne 0) {
        $breaks++; $breakList.Add("syscall_unsupported (compile): $($syscallCompile.Stderr.Trim())")
    } else {
        $syscallRun = Invoke-Native $syscallExe @() $Temp $CaseTimeoutSeconds
        if ($syscallRun.ExitCode -ne 0 -or $syscallRun.Stdout -cne "42`n") {
            $breaks++; $breakList.Add("syscall_unsupported (exit $($syscallRun.ExitCode), stdout '$($syscallRun.Stdout.Replace("`n", '\\n'))'): expected ENOSYS")
        } else {
            $ok++; $okList.Add('syscall_unsupported')
        }
    }

    $signalExe = Join-Path $Temp 'windows-signal-control.exe'
    $signalCompile = Invoke-Native $Seed0 @('compiler/seedc.sd', '--', 'tests/windows/signal_control.sd', $signalExe, 'windows') $Root $CompileTimeoutSeconds
    if ($signalCompile.ExitCode -ne 0) {
        $breaks++; $breakList.Add("signal_control (compile): $($signalCompile.Stderr.Trim())")
    } else {
        $signalRun = Invoke-Native $signalExe @() $Temp $CaseTimeoutSeconds
        if ($signalRun.ExitCode -ne 0 -or $signalRun.Stdout -cne "42`n") {
            $breaks++; $breakList.Add("signal_control (exit $($signalRun.ExitCode), stdout '$($signalRun.Stdout.Replace("`n", '\\n'))'): expected synthetic signal descriptor lifecycle and polling to pass")
        } else {
            $ok++; $okList.Add('signal_control')
        }
    }

    $driveNote = if ($mappedDrive) { " isolatedDriveRoot=$mappedDrive`:" } else { '' }
    Write-Output "Windows corpus: cases=$($ok + $refused + $gaps + $breaks + $skipped) ok=$ok refused=$refused gaps=$gaps breaks=$breaks skipped=$skipped$driveNote"
    if ($okList.Count) { Write-Output ('  ok: ' + ($okList -join ' ')) }
    if ($refusedList.Count) { Write-Output ('  refused: ' + ($refusedList -join ' ')) }
    if ($gapList.Count) { Write-Output ('  gaps: ' + ($gapList -join ' ')) }
    if ($breakList.Count) { Write-Output ('  breaks: ' + ($breakList -join ' | ')) }
    if ($skipList.Count) { Write-Output ('  skipped: ' + ($skipList -join ' ')) }
    if ($breaks -gt 0 -or $skipped -gt 0) { exit 1 }
} finally {
    if ($mappedDrive) {
        & $substPath ("${mappedDrive}:") '/D' | Out-Null
    }
    if (-not $KeepTemp -and (Test-Path -LiteralPath $Temp)) {
        Remove-Item -LiteralPath $Temp -Recurse -Force
    } elseif ($KeepTemp) {
        Write-Output "Artifacts kept at: $Temp"
    }
}
