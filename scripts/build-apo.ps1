param([switch]$SkipSmokeTest)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$vswhere = 'C:\Program Files (x86)\Microsoft Visual Studio\Installer\vswhere.exe'
if (!(Test-Path $vswhere)) { throw 'Visual Studio C++ tools not installed' }
$vs = & $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if (!$vs) { throw 'MSVC x64 compiler missing' }
$vcvars = Join-Path $vs 'VC\Auxiliary\Build\vcvars64.bat'
if (!(Test-Path $vcvars)) { throw 'vcvars64.bat missing' }
$out = Join-Path $root 'build\apo'
New-Item -ItemType Directory -Force -Path $out | Out-Null
$src = Join-Path $root 'src\AuralWeave.APO'
$cpp = Join-Path $src 'AuralWeaveAPO.cpp'
$smoke = Join-Path $src 'apo_smoke.cpp'
$dsp = Join-Path $src 'ApoDsp.cpp'
$graph = Join-Path $src 'ApoFilterGraph.cpp'
$graphTest = Join-Path $src 'apo_graph_test.cpp'
$dspTest = Join-Path $src 'apo_dsp_test.cpp'
$probe = Join-Path $src 'apo_live_probe.cpp'
$registeredSmoke = Join-Path $src 'apo_registered_smoke.cpp'
$endpointTest = Join-Path $src 'apo_endpoint_toggle_test.cpp'
$dll = Join-Path $out 'AuralWeaveAPO.dll'
$exe = Join-Path $out 'AuralWeaveAPOSmoke.exe'
$dspExe = Join-Path $out 'AuralWeaveAPODspTests.exe'
$graphExe = Join-Path $out 'AuralWeaveAPOGraphTests.exe'
$probeExe = Join-Path $out 'AuralWeaveAPOLiveProbe.exe'
$registeredSmokeExe = Join-Path $out 'AuralWeaveAPORegisteredSmoke.exe'
$endpointTestExe = Join-Path $out 'AuralWeaveAPOEndpointToggleTests.exe'
$nativeInc = Join-Path $root 'src\AuralWeave.Native\include'
$nativeSrc = Join-Path $root 'src\AuralWeave.Native\src'
$third = Join-Path $root 'third_party\rnnoise'
$rnSrc = Join-Path $third 'src'
$rnInc = Join-Path $third 'include'
if(!(Test-Path (Join-Path $third 'COPYING'))){throw 'Pinned original RNNoise license/source is required.'}
$rnNames = @('denoise', 'rnn', 'rnn_data', 'rnn_reader', 'pitch', 'kiss_fft', 'celt_lpc')
$rnFiles = ($rnNames | ForEach-Object { '"' + (Join-Path $rnSrc ($_ + '.c')) + '"' }) -join ' '
$rnObjs = ($rnNames | ForEach-Object { '"' + (Join-Path $out ($_ + '.obj')) + '"' }) -join ' '
$rnCmd = 'cl /nologo /O2 /MD /TC /D_USE_MATH_DEFINES /I"' + $rnSrc +
    '" /I"' + $rnInc + '" /c ' + $rnFiles
$nativeResampler = Join-Path $nativeSrc 'audio_resampler.cpp'
$nativeRnnoise = Join-Path $nativeSrc 'rnnoise_processor.cpp'
$nativeFiles = '"' + $nativeResampler + '" "' + $nativeRnnoise + '"'
$common = '/nologo /std:c++20 /EHsc /O2 /W4 /WX /MD /DUNICODE /D_UNICODE /utf-8 /I"' + $nativeInc + '" /I"' + $rnInc + '"'
$dllCmd = 'cl ' + $common + ' /LD "' + $cpp + '" "' + $dsp + '" "' + $graph + '" ' + $nativeFiles + ' ' + $rnObjs + ' /link /NOLOGO /MANIFEST:NO /OUT:"' + $dll +
  '" /EXPORT:DllGetClassObject /EXPORT:DllCanUnloadNow /EXPORT:DllRegisterServer /EXPORT:DllUnregisterServer audiobaseprocessingobject.lib audiomediatypecrt.lib audioeng.lib legacy_stdio_definitions.lib ole32.lib uuid.lib advapi32.lib'
$testCmd = 'cl ' + $common + ' "' + $smoke + '" /link /NOLOGO /OUT:"' + $exe + '" audiomediatypecrt.lib ole32.lib uuid.lib'
$dspTestCmd = 'cl ' + $common + ' "' + $dspTest + '" "' + $dsp + '" /link /NOLOGO /OUT:"' + $dspExe + '"'
$graphCmd = 'cl ' + $common + ' "' + $graphTest + '" "' + $graph + '" "' + $dsp + '" ' + $nativeFiles + ' ' + $rnObjs + ' /link /NOLOGO /OUT:"' + $graphExe + '"'
$probeCmd = 'cl ' + $common + ' "' + $probe + '" /link /NOLOGO /OUT:"' + $probeExe + '" audiomediatypecrt.lib ole32.lib uuid.lib'
$registeredSmokeCmd = 'cl ' + $common + ' "' + $registeredSmoke + '" /link /NOLOGO /OUT:"' + $registeredSmokeExe + '" audiomediatypecrt.lib ole32.lib uuid.lib'
$endpointCmd = 'cl ' + $common + ' "' + $endpointTest + '" /link /NOLOGO /OUT:"' + $endpointTestExe + '" audiomediatypecrt.lib ole32.lib uuid.lib'
Push-Location $out
try {
    & cmd.exe /d /s /c ('call "' + $vcvars + '" >nul && ' + $rnCmd + ' && ' + $dllCmd + ' && ' + $testCmd + ' && ' + $dspTestCmd + ' && ' + $graphCmd + ' && ' + $probeCmd + ' && ' + $registeredSmokeCmd + ' && ' + $endpointCmd)
    if ($LASTEXITCODE -ne 0) { throw "APO compiler/linker failed (exit $LASTEXITCODE)" }
    if (!(Test-Path $dll) -or !(Test-Path $exe) -or !(Test-Path $dspExe) -or !(Test-Path $graphExe) -or !(Test-Path $probeExe) -or !(Test-Path $registeredSmokeExe) -or !(Test-Path $endpointTestExe)) { throw 'APO build files missing' }
    if (!$SkipSmokeTest) {
        & $dspExe
        if ($LASTEXITCODE -ne 0) { throw "DSP filter tests failed ($LASTEXITCODE)" }
        & $graphExe
        if ($LASTEXITCODE -ne 0) { throw "Ordered graph tests failed ($LASTEXITCODE)" }
        & $exe
        if ($LASTEXITCODE -ne 0) { throw "APO COM smoke test failed ($LASTEXITCODE)" }
    }
    Write-Host "Built independent APO: $dll"
    Write-Host 'No Windows endpoints, audio services or registry entries were modified.'
} finally { Pop-Location }