[CmdletBinding()]
param(
    [string]$Seed0 = (Join-Path (Split-Path $PSScriptRoot -Parent) 'seed0.exe'),
    [int]$TimeoutSeconds = 60,
    [switch]$SkipCorpus,
    [switch]$KeepTemp
)

$ErrorActionPreference = 'Stop'
$Root = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$Seed0 = (Resolve-Path $Seed0).Path
$GoldenRoot = Join-Path $PSScriptRoot 'goldens'
$Utf8 = [Text.UTF8Encoding]::new($false)
$Temp = Join-Path ([IO.Path]::GetTempPath()) ('seed-stage0-diff-' + [guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($Temp) | Out-Null
$failures = [Collections.Generic.List[string]]::new()

function Invoke-Seed0 {
    param([string[]]$Arguments, [string]$WorkingDirectory, [int]$Timeout)
    $info = [Diagnostics.ProcessStartInfo]::new()
    $info.FileName = $Seed0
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
    if (-not $process.Start()) { throw "Could not start $Seed0" }
    $stdoutTask = $process.StandardOutput.ReadToEndAsync()
    $stderrTask = $process.StandardError.ReadToEndAsync()
    if (-not $process.WaitForExit($Timeout * 1000)) {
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

function Normalize-Text([string]$Text) {
    $Text.Replace($Temp, '@TMP@')
}

function Test-BytesEqual([byte[]]$Left, [byte[]]$Right) {
    if ($Left.Length -ne $Right.Length) { return $false }
    for ($i = 0; $i -lt $Left.Length; $i++) {
        if ($Left[$i] -ne $Right[$i]) { return $false }
    }
    return $true
}

function Get-RelativePath([string]$Path) {
    $Path.Substring($Root.Length + 1).Replace('\', '/')
}

function Read-ExpectedExit([string]$Path) {
    [int]([IO.File]::ReadAllText($Path, $Utf8).Trim())
}

try {
    # Direct interpreter/runtime programs, with output file, stdout, stderr and
    # exit status compared to the same reviewed goldens as run_diff.sh.
    foreach ($directory in @('positive', 'runtime')) {
        $sourceDir = Join-Path $PSScriptRoot $directory
        foreach ($source in Get-ChildItem $sourceDir -Filter '*.sd' | Sort-Object Name) {
            $name = $source.BaseName
            $gold = Join-Path $GoldenRoot $name
            $outputFile = Join-Path $Temp 'o1'
            Remove-Item -LiteralPath $outputFile -Force -ErrorAction SilentlyContinue
            $run = Invoke-Seed0 @((Get-RelativePath $source.FullName), '--', $outputFile) $Root $TimeoutSeconds
            $wantExit = Read-ExpectedExit ($gold + '.rc')
            if ($run.ExitCode -ne $wantExit) {
                $failures.Add("direct $directory/${name}: exit $($run.ExitCode), expected $wantExit")
                continue
            }
            $gotOut = $Utf8.GetBytes((Normalize-Text $run.Stdout))
            $wantOut = [IO.File]::ReadAllBytes($gold + '.out')
            if (-not (Test-BytesEqual $gotOut $wantOut)) {
                $failures.Add("direct $directory/${name}: stdout differs")
                continue
            }
            $gotErr = $Utf8.GetBytes((Normalize-Text $run.Stderr))
            $wantErr = [IO.File]::ReadAllBytes($gold + '.err')
            if (-not (Test-BytesEqual $gotErr $wantErr)) {
                $failures.Add("direct $directory/${name}: stderr differs")
                continue
            }
            $fileGolden = $gold + '.file'
            if (Test-Path -LiteralPath $fileGolden) {
                if (-not (Test-Path -LiteralPath $outputFile) -or
                    -not (Test-BytesEqual ([IO.File]::ReadAllBytes($outputFile)) ([IO.File]::ReadAllBytes($fileGolden)))) {
                    $failures.Add("direct $directory/${name}: output file differs")
                    continue
                }
            } elseif (Test-Path -LiteralPath $outputFile) {
                $failures.Add("direct $directory/${name}: unexpected output file")
                continue
            }
        }
    }

    # Negative checker diagnostics. The CLI writes its source-qualified error
    # to stderr; normalize the source prefix to the stable FILE: marker.
    foreach ($source in Get-ChildItem (Join-Path $PSScriptRoot 'negative') -Filter '*.sd' | Sort-Object Name) {
        $name = $source.BaseName
        $relative = Get-RelativePath $source.FullName
        $run = Invoke-Seed0 @($relative) $Root $TimeoutSeconds
        if ($run.ExitCode -eq 0) {
            $failures.Add("negative ${name}: expected rejection, got exit 0")
            continue
        }
        $got = Normalize-Text ($run.Stdout + $run.Stderr)
        $escapedName = [regex]::Escape($source.Name)
        $got = [regex]::Replace($got, "^[^\r\n]*?$escapedName`:", 'FILE:', 1)
        $expected = [IO.File]::ReadAllText((Join-Path (Join-Path $PSScriptRoot 'negative') ($name + '.err')), $Utf8).TrimEnd("`r", "`n")
        if ($got.TrimEnd("`r", "`n") -cne $expected) {
            $failures.Add("negative ${name}: diagnostic differs; got [$($got.Trim())], expected [$($expected.Trim())]")
        }
    }

    if (-not $SkipCorpus) {
        $corpusGolden = Join-Path $GoldenRoot 'corpus'
        foreach ($source in Get-ChildItem (Join-Path $Root 'examples') -Filter '*.sd' | Sort-Object Name) {
            $name = $source.BaseName
            $gold = Join-Path $corpusGolden $name
            $first = Join-Path $Temp 'a.elf'
            $second = Join-Path $Temp 'b.elf'
            Remove-Item -LiteralPath $first,$second -Force -ErrorAction SilentlyContinue
            $relative = Get-RelativePath $source.FullName
            $run = Invoke-Seed0 @('compiler/seedc.sd', '--', $relative, $first) $Root $TimeoutSeconds
            $wantExit = Read-ExpectedExit ($gold + '.rc')
            if ($run.ExitCode -ne $wantExit) {
                $failures.Add("corpus ${name}: exit $($run.ExitCode), expected $wantExit")
                continue
            }
            $gotErr = $Utf8.GetBytes((Normalize-Text $run.Stderr))
            $wantErr = [IO.File]::ReadAllBytes($gold + '.err')
            if (-not (Test-BytesEqual $gotErr $wantErr)) {
                $failures.Add("corpus ${name}: diagnostic differs")
                continue
            }
            if ($wantExit -eq 0) {
                $hash = (Get-FileHash -LiteralPath $first -Algorithm SHA256).Hash.ToLowerInvariant()
                $wantHash = [IO.File]::ReadAllText($gold + '.sha', $Utf8).Trim().ToLowerInvariant()
                if ($hash -cne $wantHash) {
                    $failures.Add("corpus ${name}: SHA-256 $hash, expected $wantHash")
                    continue
                }
                $again = Invoke-Seed0 @('compiler/seedc.sd', '--', $relative, $second) $Root $TimeoutSeconds
                if ($again.ExitCode -ne 0 -or
                    -not (Test-BytesEqual ([IO.File]::ReadAllBytes($first)) ([IO.File]::ReadAllBytes($second)))) {
                    $failures.Add("corpus ${name}: second compile differs or failed")
                }
            }
        }
    }

    if ($failures.Count -eq 0) {
        Write-Output 'seed0 differential: fails=0'
        exit 0
    }
    Write-Output "seed0 differential: fails=$($failures.Count)"
    foreach ($failure in $failures) { Write-Output "  FAIL: $failure" }
    exit 1
} finally {
    if (-not $KeepTemp -and (Test-Path -LiteralPath $Temp)) {
        Remove-Item -LiteralPath $Temp -Recurse -Force
    } elseif ($KeepTemp) {
        Write-Output "Artifacts kept at: $Temp"
    }
}
