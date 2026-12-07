@echo off
rem cmd.exe launcher for the compiled Seed dispatcher (bin/seed.exe).
rem SEED_ROOT points the project tool at the installed lib/seed layout.
set "SEED_ROOT=%~dp0..\lib\seed\"
"%~dp0seed.exe" %*
exit /b %ERRORLEVEL%
