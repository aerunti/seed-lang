@echo off
pwsh -NoProfile -ExecutionPolicy Bypass -File "%~dp0seed.ps1" %*
exit /b %ERRORLEVEL%
