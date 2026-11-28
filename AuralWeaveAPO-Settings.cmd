@echo off
setlocal
set "EXE=%~dp0build\desktop\AuralWeaveAPO.exe"
if exist "%EXE%" (
    start "" "%EXE%" %*
    exit /b 0
)
set "EXE=%ProgramFiles%\AuralWeaveAPO\Settings\AuralWeaveAPO.exe"
if exist "%EXE%" (
    start "" "%EXE%" %*
    exit /b 0
)
echo AuralWeaveAPO.exe was not found.
echo Run scripts\build-apo-ui.ps1 or install the AuralWeaveAPO Settings application.
exit /b 1
