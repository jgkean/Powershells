@echo off
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Uninstall-ChocoApp.ps1"
exit /b %ERRORLEVEL%
