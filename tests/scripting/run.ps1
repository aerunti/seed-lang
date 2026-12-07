#!/usr/bin/env pwsh
# Script-mode acceptance for Windows (Windows PowerShell 5.1 or pwsh 7):
# argv, stdin, stderr/exit, imports, the compiled-binary cache
# (hit/touch/edit/concurrency/TTL), spaces in paths, and the documented env
# gate. The POSIX twin is run.sh.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if (-not (Test-Path variable:IsWindows)) {
    $IsWindows = ($env:OS -eq 'Windows_NT') -or
        ([System.Environment]::OSVersion.Platform -eq 'Win32NT')
}
if (-not $IsWindows) {
    [Console]::Error.WriteLine('scripting: run.ps1 is the Windows runner; use run.sh')
    exit 2
}

$Here = $PSScriptRoot
$Root = (Resolve-Path (Join-Path $Here '../..')).Path
$Seedc = if ($env:SEEDC_BIN) { $env:SEEDC_BIN } else { Join-Path $Root '.build/seedc.exe' }
$Runner = Join-Path $Root '.build/seed_run.exe'
$Project = Join-Path $Root '.build/seed_project.exe'
$Tmp = Join-Path ([IO.Path]::GetTempPath()) ('seed-scripting-' + [guid]::NewGuid().ToString('N'))
$Fails = 0
$Checks = 0

function Ok { $script:Checks++ }
function Bad([string]$Message) {
    $script:Checks++
    $script:Fails++
    [Console]::Error.WriteLine("FAIL: $Message")
}
function Eq([string]$Name, [string]$Got, [string]$Want) {
    # Windows console output joins lines with CRLF even when the program wrote
    # LF; normalize the transport, not the program's bytes.
    $Got = $Got -replace "`r`n", "`n"
    $Want = $Want -replace "`r`n", "`n"
    if ($Got -eq $Want) { Ok } else { Bad "$Name`: expected [$Want], got [$Got]" }
}
function Die([string]$Message) {
    [Console]::Error.WriteLine("scripting: $Message")
    exit 1
}

if (-not (Test-Path -LiteralPath $Seedc -PathType Leaf)) { Die "compiler not found: $Seedc (set SEEDC_BIN)" }
if (-not (Test-Path -LiteralPath $Runner -PathType Leaf)) {
    & $Seedc (Join-Path $Root 'tools/seed/seed_run.sd') $Runner windows
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $Runner -PathType Leaf)) {
        Die "runner build failed: $Runner"
    }
}
if (-not (Test-Path -LiteralPath $Project -PathType Leaf)) {
    & $Seedc (Join-Path $Root 'tools/seed/seed_project.sd') $Project windows
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $Project -PathType Leaf)) {
        Die "project tool build failed: $Project"
    }
}

[void][IO.Directory]::CreateDirectory($Tmp)
[void][IO.Directory]::CreateDirectory((Join-Path $Tmp 'cache'))
try {
    $logSeedc = Join-Path $Tmp 'seedc-log.ps1'
    @"
param([Parameter(ValueFromRemainingArguments = `$true)][string[]]`$Rest)
Add-Content -LiteralPath '$Tmp\compile.log' -Value (`$Rest -join ' ')
& '$Seedc' @Rest
exit `$LASTEXITCODE
"@ | Set-Content -LiteralPath $logSeedc -Encoding UTF8
    $env:SEEDC_BIN = $logSeedc
    $env:SEED_BIN = Join-Path $Tmp 'cache'
    $env:SEED_ROOT = $Root
    $env:SEED_RUNNER = $Runner
    if (Test-Path variable:SEED_SCRIPT_TTL) { Remove-Item variable:SEED_SCRIPT_TTL }

    $script:LastRunnerExit = 0
    function Invoke-Runner([string[]]$RunnerArgs) {
        $savedEap = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        $out = & $Runner @RunnerArgs 2>$null
        $ErrorActionPreference = $savedEap
        $script:LastRunnerExit = $LASTEXITCODE
        return $out
    }
    function Invoke-Project([string[]]$RunnerArgs) {
        $savedEap = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        $out = & $Project @RunnerArgs 2>$null
        $ErrorActionPreference = $savedEap
        $script:LastRunnerExit = $LASTEXITCODE
        return $out
    }
    function Compiles {
        if (Test-Path -LiteralPath (Join-Path $Tmp 'compile.log') -PathType Leaf) {
            return (Get-Content -LiteralPath (Join-Path $Tmp 'compile.log') | Measure-Object -Line).Lines
        }
        return 0
    }
    function Reset-Cache {
        Remove-Item -Recurse -Force (Join-Path $Tmp 'cache') -ErrorAction SilentlyContinue
        New-Item -ItemType Directory -Path (Join-Path $Tmp 'cache') | Out-Null
        Remove-Item -LiteralPath (Join-Path $Tmp 'compile.log') -Force -ErrorAction SilentlyContinue
    }

    # 1. seed run FILE.sd
    $hello = Join-Path $Here 'hello.sd'
    Eq 'hello via seed run' ((Invoke-Runner @($hello)) | Out-String).Trim() 'hello-script'

    # 2. seed project run FILE.sd
    Eq 'hello via seed_project' ((Invoke-Project @('run', $hello)) | Out-String).Trim() 'hello-script'

    # 3. argv: 0, spaces, 63 cap (the compiled runner's argv contract)
    Reset-Cache
    $argsFile = Join-Path $Here 'args.sd'
    Eq 'args 0' (((Invoke-Runner @($argsFile)) | Select-Object -First 1)) '0'
    $spaced = @(Invoke-Runner @($argsFile, 'alpha', 'beta gamma', 'delta'))
    Eq 'args count' $spaced[0] '3'
    Eq 'args spaced' $spaced[2] 'beta gamma'
    $many = @(1..70 | ForEach-Object { "$_" })
    $capped = @(Invoke-Runner (@($argsFile) + $many))
    Eq 'args 63 cap' $capped[0] '63'

    # 4. stdin (cmd pipe, CRLF)
    $stdinFile = Join-Path $Here 'stdin.sd'
    $stdinData = Join-Path $Tmp 'stdin.txt'
    [IO.File]::WriteAllText($stdinData, "one`r`ntwo`r`n")
    $pipe = "type ""$stdinData"" | ""$Runner"" ""$stdinFile"""
    $out = (cmd /c $pipe | Out-String).Trim()
    Eq 'stdin crlf' $out "first=one`nsecond=two`neof_len=0"

    # 5. stderr and exit code
    $exitFile = Join-Path $Here 'exit.sd'
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $Runner
    $psi.Arguments = "`"$exitFile`""
    $psi.UseShellExecute = $false
    $psi.RedirectStandardError = $true
    $psi.RedirectStandardOutput = $true
    $p = [System.Diagnostics.Process]::Start($psi)
    $stderr = $p.StandardError.ReadToEnd()
    [void]$p.StandardOutput.ReadToEnd()
    $p.WaitForExit()
    Eq 'exit code' "$($p.ExitCode)" '7'
    Eq 'stderr' $stderr.Trim() 'diagnostic'

    # 6. imports
    Eq 'import' ((Invoke-Runner @((Join-Path $Here 'import.sd'))) | Out-String).Trim() 'hi script'

    # 7. error keeps the real line with a shebang on line 1
    $errFile = Join-Path $Here 'error.sd'
    $saved = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $msg = (& $Runner $errFile 2>&1 | Out-String)
    $ErrorActionPreference = $saved
    if ($msg -match 'line 3') { Ok } else { Bad "diagnostic line: $msg" }

    # 8. env (Win32 GetEnvironmentVariableW -> UTF-8)
    $envFile = Join-Path $Here 'env.sd'
    $savedHome = $env:HOME
    $env:HOME = 'C:\seed-home'
    $out = (Invoke-Runner @($envFile) | Out-String)
    if ($null -eq $savedHome) { Remove-Item Env:HOME -ErrorAction SilentlyContinue }
    else { $env:HOME = $savedHome }
    Eq 'env' $out.Trim() "home=C:\seed-home`nmissing=[]"

    # 9. cache: compile once, reuse, touch keeps, edit invalidates
    Reset-Cache
    $cacheFile = Join-Path $Tmp 'cachetest.sd'
    Copy-Item -LiteralPath $hello -Destination $cacheFile -Force
    [void](Invoke-Runner @($cacheFile))
    Eq 'cache first compile' "$(Compiles)" '1'
    [void](Invoke-Runner @($cacheFile))
    Eq 'cache hit' "$(Compiles)" '1'
    $cacheStat = (Invoke-Runner @('cache', 'stat') | Out-String)
    if ($cacheStat -match 'hits=1' -and $cacheStat -match 'misses=1' -and
        $cacheStat -match 'compiles=1') { Ok }
    else { Bad "cache stats: $cacheStat" }
    Start-Sleep -Milliseconds 1100
    (Get-Item -LiteralPath $cacheFile).LastWriteTime = Get-Date
    [void](Invoke-Runner @($cacheFile))
    Eq 'cache touch' "$(Compiles)" '1'
    Add-Content -LiteralPath $cacheFile -Value '// cache edit'
    [void](Invoke-Runner @($cacheFile))
    Eq 'cache edit' "$(Compiles)" '2'

    # 10. concurrent first runs compile once
    Reset-Cache
    $a = Start-Process -FilePath $Runner -ArgumentList @($hello) -PassThru -WindowStyle Hidden
    $b = Start-Process -FilePath $Runner -ArgumentList @($hello) -PassThru -WindowStyle Hidden
    $a.WaitForExit(); $b.WaitForExit()
    Eq 'cache concurrency' "$(Compiles)" '1'

    # 11. path with a space
    $spaceDir = Join-Path $Tmp 'dir with space'
    [void][IO.Directory]::CreateDirectory($spaceDir)
    $spaceFile = Join-Path $spaceDir 'hello.sd'
    Copy-Item -LiteralPath $hello -Destination $spaceFile -Force
    Eq 'space path' ((Invoke-Runner @($spaceFile)) | Out-String).Trim() 'hello-script'

    # 11b. BOM + CRLF source
    $bomFile = Join-Path $Tmp 'bom.sd'
    $bomText = [IO.File]::ReadAllText($hello) -replace "`r?`n", "`r`n"
    $bomBytes = [byte[]](0xEF, 0xBB, 0xBF) + [Text.Encoding]::UTF8.GetBytes($bomText)
    [IO.File]::WriteAllBytes($bomFile, $bomBytes)
    Eq 'bom crlf' ((Invoke-Runner @($bomFile)) | Out-String).Trim() 'hello-script'

    # 11c. cwd/chdir
    $cwdOut = (Invoke-Runner @((Join-Path $Here 'cwd.sd')) | Out-String)
    Eq 'cwd chdir' $cwdOut.Trim() "before_ok=true`nchdir=0`nchdir_back=0`nat_before=true`nchdir_bad_negative=true"

    # 11d. mutable filesystem
    $fsOut = (Invoke-Runner @((Join-Path $Here 'fs.sd')) | Out-String)
    Eq 'fs mkdir rename remove' $fsOut.Trim() "mkdir=0`nfile_exists=true`nstat_dir=1`nstat_file=0`nrename=0`nmoved=true`nold_gone=true`nrm_file=0`nfile_gone=true`nstat_gone=-1`nrm_dir=0`nrecreate=0`nrm_dir2=0"

    # 11e. process run/capture (CreateProcessA + CreatePipe)
    $procOut = (Invoke-Runner @((Join-Path $Here 'process_win.sd')) | Out-String)
    Eq 'process run capture' $procOut.Trim() "capture_nonempty=true`ncapture_status=0`nrun=7`nrun_status=7`nmissing=-1"

    # 11f. process timeout (WaitForSingleObject + TerminateProcess)
    $timeoutOut = (Invoke-Runner @((Join-Path $Here 'timeout_win.sd')) | Out-String)
    Eq 'process timeout' $timeoutOut.Trim() "rc=124`nfast=true`nstatus=124"

    # 11g. Signals on Windows are console events; TerminateProcess is the kill\n    # primitive and is covered by the process timeout check above (124).\n\n    # 12. cache stat and TTL clean
    $stat = (& $Runner cache stat | Out-String)
    if ($stat -match 'scripts=([1-9][0-9]*)') { Ok } else { Bad "cache stat: $stat" }
    $env:SEED_SCRIPT_TTL = '1'
    Start-Sleep -Seconds 2
    [void](Invoke-Runner @('cache', 'clean'))
    Remove-Item Env:SEED_SCRIPT_TTL
    $stat = (& $Runner cache stat | Out-String)
    if ($stat -match 'scripts=0 ') { Ok } else { Bad "cache ttl clean: $stat" }

    Write-Output "scripting: $Checks checks, $Fails failures"
    if ($Fails -ne 0) { exit 1 }
} finally {
    Remove-Item -Recurse -Force $Tmp -ErrorAction SilentlyContinue
}
