#Requires -Version 5.1
[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$root=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$stage=Join-Path $root 'build\wpf-archive'
$zip=Join-Path $root 'dist\AuralWeaveAPO-Windows-x64.zip'
$desktop=Join-Path $root 'build\desktop'
$native=Join-Path $root 'build\apo\AuralWeaveAPO.dll'
if(!(Test-Path -LiteralPath (Join-Path $desktop 'AuralWeaveAPO.exe'))){throw 'Build WPF app first.'}
if(!(Test-Path -LiteralPath $native)){throw 'Build native APO first.'}
$paths=@(
 'README.md','LICENSE','AuralWeaveAPO-Settings.cmd',
 'scripts\install-settings-ui.ps1','scripts\register-com-only.ps1',
 'docs\DESKTOP_UI.md','docs\APO_DEPLOYMENT.md',
 'docs\FILTER_PARITY_AND_DEPLOYMENT.md','docs\VST_HOST.md',
 'third_party\rnnoise\COPYING','third_party\vst3\LICENSE.txt',
 'scripts\build-vst-host.ps1','scripts\test-apo-schema-v2.ps1',
 'docs\OFFICIAL_DRIVER_INSTALLATION_PLAN.md','docs\DEVICE_TOGGLE.md'
)
if(Test-Path -LiteralPath $stage){Remove-Item -LiteralPath $stage -Recurse -Force}
New-Item -ItemType Directory -Path $stage -Force|Out-Null
Copy-Item -LiteralPath $desktop -Destination (Join-Path $stage 'build\desktop') -Recurse -Force
New-Item -ItemType Directory -Path (Join-Path $stage 'build\apo') -Force|Out-Null
Copy-Item -LiteralPath $native -Destination (Join-Path $stage 'build\apo\AuralWeaveAPO.dll')
$vstHost=Join-Path $root 'build\apo\AuralWeaveAPOVstHost.exe'
if(!(Test-Path -LiteralPath $vstHost)){throw 'Build the isolated VST host before packaging.'}
Copy-Item -LiteralPath $vstHost -Destination (Join-Path $stage 'build\apo\AuralWeaveAPOVstHost.exe')
foreach($item in $paths){
 $src=Join-Path $root $item
 if(!(Test-Path -LiteralPath $src)){throw "Package source missing: $item"}
 $dst=Join-Path $stage $item
 New-Item -ItemType Directory -Path (Split-Path $dst -Parent) -Force|Out-Null
 Copy-Item -LiteralPath $src -Destination $dst
}
$note=@'
AuralWeaveAPO — Windows x64

Main desktop program: build\desktop\AuralWeaveAPO.exe
Optional elevated UI installation: scripts\install-settings-ui.ps1 -Action Install
Optional COM-only registration: scripts\register-com-only.ps1 -Action Register

IMPORTANT:
- The per-device checkbox and Filters are saved independently in the registry.
- This build does NOT install a signed driver extension/component INF.
- The bundled VST2/VST3 host is an isolated probe; NOT live APO DSP.
- Third-party plugins must not run elevated or inside audiodg.exe.
- Adding/Enabling an endpoint does NOT cause Windows to route live audio
  through this APO until a correct driver association has been deployed.
- Existing Realtek composite effects and Windows audio security are unchanged.
- The DLL is UNSIGNED and COM-only registration does not install the
  APO into the Windows Audio Engine.
'@
[IO.File]::WriteAllText((Join-Path $stage 'IMPORTANT_READ_FIRST.txt'),
 $note,[Text.UTF8Encoding]::new($false))
New-Item -ItemType Directory -Path (Split-Path $zip -Parent) -Force|Out-Null
if(Test-Path -LiteralPath $zip){Remove-Item -LiteralPath $zip -Force}
Compress-Archive -Path (Join-Path $stage '*') -DestinationPath $zip -Force
if(!(Test-Path -LiteralPath $zip)){throw 'Failed creating desktop package'}
Write-Host "WPF desktop archive: $zip"
Write-Host ('Bytes: '+(Get-Item $zip).Length)
Write-Host 'No Windows audio device/driver settings modified.'