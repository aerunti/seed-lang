$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$temp = Join-Path ([IO.Path]::GetTempPath()) ('seed-http-signal-' + [guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($temp)
$exe = Join-Path $temp 'http_signal_integration.exe'

Add-Type @'
using System;
using System.Runtime.InteropServices;
using System.Text;
public static class SeedConsoleChild {
  [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
  public struct StartupInfo {
    public int cb;
    public string lpReserved, lpDesktop, lpTitle;
    public int dwX, dwY, dwXSize, dwYSize, dwXCountChars, dwYCountChars;
    public int dwFillAttribute, dwFlags;
    public short wShowWindow, cbReserved2;
    public IntPtr lpReserved2, hStdInput, hStdOutput, hStdError;
  }
  [StructLayout(LayoutKind.Sequential)] public struct ProcessInfo {
    public IntPtr hProcess, hThread;
    public int processId, threadId;
  }
  [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
  public static extern bool CreateProcess(string app, StringBuilder cmd,
    IntPtr procAttr, IntPtr threadAttr, bool inherit, uint flags,
    IntPtr environment, string cwd, ref StartupInfo startup, out ProcessInfo info);
  [DllImport("kernel32.dll", SetLastError=true)]
  public static extern bool GenerateConsoleCtrlEvent(uint type, uint group);
  [DllImport("kernel32.dll", SetLastError=true)]
  public static extern uint WaitForSingleObject(IntPtr handle, uint ms);
  [DllImport("kernel32.dll", SetLastError=true)]
  public static extern bool GetExitCodeProcess(IntPtr handle, out uint code);
  [DllImport("kernel32.dll")] public static extern bool CloseHandle(IntPtr handle);
}
'@

Push-Location $root
try {
  $compile = & 'bootstrap/seed0.exe' 'compiler/seedc.sd' -- `
      'tests/windows/http_signal_integration.sd' $exe windows 2>&1
} finally { Pop-Location }
if ($LASTEXITCODE -ne 0) { throw "HTTP signal fixture compilation failed: $compile" }

$startup = [SeedConsoleChild+StartupInfo]::new()
$startup.cb = [Runtime.InteropServices.Marshal]::SizeOf($startup)
$process = [SeedConsoleChild+ProcessInfo]::new()
$command = [Text.StringBuilder]::new('"' + $exe + '"')
if (-not [SeedConsoleChild]::CreateProcess($exe, $command, [IntPtr]::Zero,
    [IntPtr]::Zero, $true, 0x200, [IntPtr]::Zero, $root,
    [ref]$startup, [ref]$process)) {
  throw "HTTP signal fixture launch failed: $([Runtime.InteropServices.Marshal]::GetLastWin32Error())"
}

try {
  $ready = $false
  for ($i = 0; $i -lt 200; $i++) {
    if (Get-NetTCPConnection -State Listen -LocalPort 39440 -ErrorAction SilentlyContinue) {
      $ready = $true
      break
    }
    Start-Sleep -Milliseconds 25
  }
  if (-not $ready) { throw 'HTTP signal fixture did not bind its listener' }

  function Invoke-Route([string]$path) {
    $client = [Net.Sockets.TcpClient]::new('127.0.0.1', 39440)
    $client.ReceiveTimeout = 5000
    try {
      $stream = $client.GetStream()
      $request = [Text.Encoding]::ASCII.GetBytes(
          "GET $path HTTP/1.1`r`nHost: localhost`r`nConnection: close`r`n`r`n")
      $stream.Write($request, 0, $request.Length)
      $buffer = [byte[]]::new(4096)
      $response = [Text.StringBuilder]::new()
      while (($count = $stream.Read($buffer, 0, $buffer.Length)) -gt 0) {
        [void]$response.Append([Text.Encoding]::ASCII.GetString($buffer, 0, $count))
      }
      return $response.ToString()
    } finally { $client.Dispose() }
  }

  $one = Invoke-Route '/one'
  $two = Invoke-Route '/two'
  if ($one -notmatch '200' -or $one -notmatch 'one' -or
      $two -notmatch '200' -or $two -notmatch 'two') {
    throw "HTTP route responses were incorrect: [$one] [$two]"
  }
  if (-not [SeedConsoleChild]::GenerateConsoleCtrlEvent(1, [uint32]$process.processId)) {
    throw "Ctrl+Break delivery failed: $([Runtime.InteropServices.Marshal]::GetLastWin32Error())"
  }
  if ([SeedConsoleChild]::WaitForSingleObject($process.hProcess, 10000) -ne 0) {
    throw 'Signal-supervised HTTP server did not stop after Ctrl+Break'
  }
  [uint32]$exitCode = 0
  [void][SeedConsoleChild]::GetExitCodeProcess($process.hProcess, [ref]$exitCode)
  if ($exitCode -ne 0) { throw "Signal-supervised HTTP server exited with $exitCode" }
  'Windows HTTP Ctrl+Break integration passed: two routes and graceful worker shutdown'
} finally {
  if ([SeedConsoleChild]::WaitForSingleObject($process.hProcess, 0) -ne 0) {
    Stop-Process -Id $process.processId -Force -ErrorAction SilentlyContinue
  }
  [void][SeedConsoleChild]::CloseHandle($process.hThread)
  [void][SeedConsoleChild]::CloseHandle($process.hProcess)
  Remove-Item -LiteralPath $temp -Recurse -Force
}
