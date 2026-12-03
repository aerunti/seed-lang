[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Seedc
)

# Regression: a source invoked through a Windows backslash path must resolve
# its imports relative to that source, not to the working directory.
$ErrorActionPreference = 'Stop'
$Seedc = (Resolve-Path $Seedc).Path
$Temp = Join-Path ([IO.Path]::GetTempPath()) ('seed-import-path-' + [guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory((Join-Path $Temp 'lib')) | Out-Null
[IO.Directory]::CreateDirectory((Join-Path $Temp 'app')) | Out-Null
$utf8 = [Text.UTF8Encoding]::new($false)

function Invoke-Checked {
    param([string]$Name, [string]$Source, [string]$Output)
    & $Seedc $Source $Output windows
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $Output -PathType Leaf)) {
        throw "${Name}: compile failed (exit $LASTEXITCODE)"
    }
    $actual = (& $Output 2>&1 | Out-String).Trim()
    if ($LASTEXITCODE -ne 0 -or $actual -ne '42') {
        throw "${Name}: run failed (exit $LASTEXITCODE, output '$actual')"
    }
}

try {
    [IO.File]::WriteAllText((Join-Path $Temp 'lib/helper.sd'),
        "pub fn helper() -> int { return 42; }`n", $utf8)
    [IO.File]::WriteAllText((Join-Path $Temp 'app/main.sd'),
        "import `"..\lib\helper.sd`";`nfn main() { print(helper()); }`n", $utf8)

    # Absolute path with backslashes: the regression this gate exists for.
    Invoke-Checked 'backslash source path' `
        (Join-Path $Temp 'app\main.sd') (Join-Path $Temp 'backslash.exe')

    # The same program through forward slashes keeps working.
    Invoke-Checked 'forward-slash source path' `
        (Join-Path $Temp 'app/main.sd') (Join-Path $Temp 'slash.exe')

    Write-Host 'windows-import-path: ok (backslash and forward-slash imports)'
} finally {
    Remove-Item -LiteralPath $Temp -Recurse -Force -ErrorAction SilentlyContinue
}
