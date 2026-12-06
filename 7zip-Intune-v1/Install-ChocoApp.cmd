@echo off
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Install-ChocoApp.ps1"
exit /b %ERRORLEVEL%
