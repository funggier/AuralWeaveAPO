@echo off
setlocal
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0scripts\AuralWeaveAPO-Settings.ps1" %*
exit /b %ERRORLEVEL%
