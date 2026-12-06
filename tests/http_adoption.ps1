#!/usr/bin/env pwsh
# HTTP adoption gate for Windows: the same Seed server as http_adoption.sh,
# built with the PE target, answers one loopback request.
param(
    [string]$Seedc = (Join-Path $PSScriptRoot '..\.build\seedc.exe')
)
$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $PSScriptRoot
if (-not (Test-Path (Join-Path $Root '..\seed-libs\http\src'))) {
    Write-Host 'http-adoption: skipped (../seed-libs/http not present)'
    exit 0
}
$tmp = Join-Path ([IO.Path]::GetTempPath()) ('seed-http-adoption-' + [guid]::NewGuid())
[IO.Directory]::CreateDirectory($tmp) | Out-Null
$server = Join-Path $tmp 'server.exe'
$log = Join-Path $tmp 'server.log'
$errlog = Join-Path $tmp 'server.err'
$proc = $null
try {
    & $Seedc (Join-Path $Root 'tests\http_adoption\server.sd') $server 'windows' 2> $errlog
    if ($LASTEXITCODE -ne 0) {
        Write-Host 'http-adoption: FAIL (compile)' -ForegroundColor Red
        Get-Content $errlog -ErrorAction SilentlyContinue
        exit 1
    }
    $port = Get-Random -Minimum 30000 -Maximum 39999
    $proc = Start-Process -FilePath $server -ArgumentList "$port" -PassThru `
        -NoNewWindow -RedirectStandardOutput $log -RedirectStandardError $errlog
    $client = $null
    $stream = $null
    for ($i = 0; $i -lt 100 -and $null -eq $client; $i++) {
        try {
            $client = [Net.Sockets.TcpClient]::new('127.0.0.1', $port)
        } catch {
            Start-Sleep -Milliseconds 50
        }
    }
    if ($null -eq $client) {
        Write-Host "http-adoption: FAIL (server did not listen on $port)" -ForegroundColor Red
        exit 1
    }
    $stream = $client.GetStream()
    $stream.ReadTimeout = 5000
    $request = [Text.Encoding]::ASCII.GetBytes(
        "GET /adopt HTTP/1.1`r`nHost: localhost`r`nConnection: close`r`n`r`n")
    $stream.Write($request, 0, $request.Length)
    $reader = [IO.StreamReader]::new($stream, [Text.Encoding]::UTF8)
    $response = $reader.ReadToEnd()
    $reader.Dispose()
    $client.Close()
    if ($null -ne $proc) { [void]$proc.WaitForExit(5000) }
    if ($response -notmatch 'HTTP/1\.1 200') {
        Write-Host "http-adoption: FAIL (missing 200): $response" -ForegroundColor Red
        exit 1
    }
    if ($response -notmatch '"sum":13') {
        Write-Host "http-adoption: FAIL (body): $response" -ForegroundColor Red
        exit 1
    }
    Write-Host 'http-adoption: ok (200, {"sum":13})'
} finally {
    if ($null -ne $proc -and -not $proc.HasExited) { $proc.Kill() }
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
