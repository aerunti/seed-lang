@echo off
rem Windows script runner: `sdrun FILE.sd [args...]`.
rem In an installed prefix seed_run.exe lives in ..\lib\seed; in the checkout it
rem sits next to this file (tools/) or in .build.
setlocal
set "dir=%~dp0"
if not exist "%dir%seed_run.exe" set "dir=%~dp0..\lib\seed\"
if not exist "%dir%seed_run.exe" set "dir=%~dp0..\.build\"
"%dir%seed_run.exe" %*
exit /b %ERRORLEVEL%
