param()
$ErrorActionPreference='Stop'
$root=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$vswhere='C:\Program Files (x86)\Microsoft Visual Studio\Installer\vswhere.exe'
if(!(Test-Path $vswhere)){throw 'Visual Studio C++ toolchain unavailable.'}
$vs=& $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if(!$vs){throw 'MSVC compiler unavailable.'}
$vcvars=Join-Path $vs 'VC\Auxiliary\Build\vcvars64.bat'
$native=Join-Path $root 'src\AuralWeave.Native'
$include=Join-Path $native 'include'
$sdk=Join-Path $root 'third_party\vst3'
if(!(Test-Path (Join-Path $sdk 'LICENSE.txt'))){throw 'Original VST3 SDK license missing.'}
$src=Join-Path $native 'src'
$hostSource=Join-Path $root 'src\AuralWeave.APO\apo_vst_host.cpp'
$out=Join-Path $root 'build\apo'
New-Item -ItemType Directory -Path $out -Force|Out-Null
$exe=Join-Path $out 'AuralWeaveAPOVstHost.exe'
$common='/nologo /std:c++20 /EHsc /O2 /W4 /WX /MD /DUNICODE /D_UNICODE /utf-8 /I"'+$include+'" /external:W0 /external:I"'+$sdk+'"'
$sourceFiles=@($hostSource,
 (Join-Path $src 'vst2_plugin.cpp'),
 (Join-Path $src 'vst3_plugin.cpp'),
 (Join-Path $src 'vst_editor_window.cpp'))
$quoted=($sourceFiles | ForEach-Object{'"'+$_+'"'}) -join ' '
$command='cl '+$common+' '+$quoted+' /link /NOLOGO /OUT:"'+$exe+'" ole32.lib user32.lib gdi32.lib comctl32.lib uuid.lib advapi32.lib'
Push-Location $out
try{
 & cmd.exe /d /s /c ('call "'+$vcvars+'" >nul && '+$command)
 if($LASTEXITCODE -ne 0){throw "VST host build failed ($LASTEXITCODE)."}
 if(!(Test-Path $exe)){throw 'VST host EXE absent after compile.'}
 & $exe --info
 if($LASTEXITCODE -ne 0){throw 'VST host --info failed.'}
 Write-Host "Built isolated VST2/VST3 probe host: $exe"
 Write-Host 'External plug-ins are not loaded during build or elevated tests.'
}finally{Pop-Location}