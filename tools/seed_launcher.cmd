@echo off
rem cmd.exe launcher for seed.ps1. PowerShell 7 is preferred; Windows
rem PowerShell 5.1 also runs script mode when pwsh is not installed.
where pwsh >nul 2>nul
if %ERRORLEVEL%==0 (
  pwsh -NoProfile -ExecutionPolicy Bypass -File "%~dp0seed.ps1" %*
) else (
  powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0seed.ps1" %*
)
exit /b %ERRORLEVEL%
