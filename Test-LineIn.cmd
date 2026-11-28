@echo off
setlocal
set "SCRIPT=%~dp0scripts\test-linein.ps1"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT%" %*
set "RESULT=%ERRORLEVEL%"
echo.
if not "%RESULT%"=="0" echo Diagnostics blocked or failed; no audio device settings were changed.
pause
exit /b %RESULT%
