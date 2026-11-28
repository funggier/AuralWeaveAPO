#Requires -Version 5.1
[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$root=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$vswhere='C:\Program Files (x86)\Microsoft Visual Studio\Installer\vswhere.exe'
if(!(Test-Path $vswhere)){throw 'MSVC x64 toolchain missing.'}
$vs=& $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if(!$vs){throw 'Cannot locate MSVC x64 compiler.'}
$vars=Join-Path $vs 'VC\Auxiliary\Build\vcvars64.bat'
$source=Join-Path $root 'src\AuralWeave.APO\apo_endpoint_monitor.cpp'
$out=Join-Path $root 'build\apo'
$exe=Join-Path $out 'AuralWeaveAPOEndpointMonitor.exe'
New-Item -Path $out -ItemType Directory -Force|Out-Null
Push-Location $out
try{
 $cmd='cl /nologo /std:c++20 /EHsc /O2 /W4 /WX /MD /DUNICODE /D_UNICODE /utf-8 "'+
       $source+'" /link /NOLOGO /OUT:"'+$exe+'" ole32.lib uuid.lib advapi32.lib'
 & cmd.exe /d /s /c ('call "'+$vars+'" >nul && '+$cmd)
 if($LASTEXITCODE -ne 0){throw "Endpoint meter build failed: $LASTEXITCODE"}
 if(!(Test-Path $exe)){throw 'Missing monitor EXE.'}
 Write-Host ('PASS: Passive monitor built: '+$exe)
 Write-Host 'The build does not open audio devices or change Windows services.'
}finally{Pop-Location}
