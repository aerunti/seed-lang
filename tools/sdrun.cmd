@echo off
rem Windows script runner: `sdrun FILE.sd [args...]`.
rem In an installed prefix seed_run.ps1 lives in ..\lib\seed; in the checkout it
rem sits next to this file.
setlocal
set "dir=%~dp0"
if not exist "%dir%seed_run.ps1" set "dir=%~dp0..\lib\seed\"
powershell -NoProfile -ExecutionPolicy Bypass -File "%dir%seed_run.ps1" %*
exit /b %ERRORLEVEL%
