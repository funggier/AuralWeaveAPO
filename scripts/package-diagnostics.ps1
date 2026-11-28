#Requires -Version 5.1
# Create a signed-driver-INCOMPLETE diagnostic archive; never installs drivers.
[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$root=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$package=Join-Path $root 'build\apo\package-stage'
$zip=Join-Path $root 'dist\AuralWeaveAPO-Windows-x64-diagnostics.zip'
$items=@(
 'build\apo\AuralWeaveAPO.dll',
 'build\apo\AuralWeaveAPOSmoke.exe',
 'build\apo\AuralWeaveAPODspTests.exe',
 'build\apo\AuralWeaveAPOGraphTests.exe',
 'build\apo\AuralWeaveAPOVstHost.exe',
 'build\apo\AuralWeaveAPOLiveProbe.exe',
 'build\apo\AuralWeaveAPORegisteredSmoke.exe',
 'build\apo\AuralWeaveAPOEndpointToggleTests.exe',
 'build\apo\AuralWeaveAPOEndpointMonitor.exe',
 'scripts\build-endpoint-monitor.ps1',
 'scripts\monitor-linein.ps1',
 'scripts\summarize-linein-meter.ps1',
 'scripts\check-audio-engine.ps1',
 'docs\LINEIN_MONITOR.md',
 'docs\DRIVER_ENGINEERING_STATUS.md',
 'scripts\manage-apo.ps1',
 'scripts\test-linein.ps1',
 'scripts\register-com-only.ps1',
 'scripts\AuralWeaveAPO-Settings.ps1',
 'scripts\install-settings-ui.ps1',
 'scripts\test-endpoint-toggle.ps1',
 'scripts\test-apo-schema-v2.ps1',
 'scripts\build-vst-host.ps1',
 'scripts\build-apo.ps1',
 'Test-LineIn.cmd',
 'AuralWeaveAPO-Settings.cmd',
 'README.md',
 'docs\APO_DEPLOYMENT.md',
 'docs\OFFICIAL_DRIVER_INSTALLATION_PLAN.md',
 'docs\COM_REGISTRATION.md',
 'docs\DEVICE_TOGGLE.md',
 'docs\FILTER_PARITY_AND_DEPLOYMENT.md',
 'docs\VST_HOST.md',
 'third_party\vst3\LICENSE.txt',
 'third_party\rnnoise\COPYING',
 'LICENSE'
)
foreach($item in $items){
 if(!(Test-Path -LiteralPath (Join-Path $root $item))){throw "Required package file missing: $item"}
}
if(Test-Path -LiteralPath $package){Remove-Item -LiteralPath $package -Recurse -Force}
New-Item -ItemType Directory -Path $package -Force | Out-Null
foreach($item in $items){
 $from=Join-Path $root $item
 $to=Join-Path $package $item
 New-Item -ItemType Directory -Path (Split-Path $to -Parent) -Force | Out-Null
 Copy-Item -LiteralPath $from -Destination $to -Force
}
$info=[ordered]@{
 Name='AuralWeaveAPO'
 ArtifactType='UNSIGNED_DIAGNOSTIC_ONLY'
 Architecture='Windows x64'
 DriverInstalled=$false
 PerDeviceSettingsUiSupported=$true
 PerDeviceSettingIsNotAudioEngineActivation=$true
 ComOnlyRegistrationSupported=$true
 ComOnlyRegistrationIsNotEndpointActivation=$true
 APOAttachedToEndpoint=$false
 OfficialInfIncluded=$false
 Windows10InfClassRequired='SoftwareComponent'
 Windows11InfClassRequired='AudioProcessingObject'
 RegistryAndProtectedAudioUnchanged=$true
 NotForDistributionAsWorkingDriver=$true
 Commit=(git -C $root rev-parse HEAD)
}
[IO.File]::WriteAllText((Join-Path $package 'PACKAGE_STATUS.json'),
 (ConvertTo-Json $info -Depth 6),[Text.UTF8Encoding]::new($false))
$notice=@'
AuralWeaveAPO Windows x64 diagnostics package
============================================
This is NOT an installed Windows APO or signed driver package.
It cannot transparently process Line In in Discord until properly deployed.

You can run scripts/monitor-linein.ps1 to observe the endpoint's
read-only meter and audiodg process without opening a recording stream.
The CSV is stored locally and contains no audio sample data.

You can run Test-LineIn.cmd for a READ-ONLY preflight and 2-second
local COM audio-processing test; no audio is saved or played.
COM-only registration is available to administrators in
scripts/register-com-only.ps1. It DOES NOT associate any audio endpoint.
For development, build-apo.ps1 requires MSVC/Windows SDK.

Do not manually overwrite Realtek effects or disable Windows audio
security to force an unsigned plugin to load. Realtek Line In already
has an OEM composite endpoint effect.
See docs/APO_DEPLOYMENT.md and README.md.
'@
[IO.File]::WriteAllText((Join-Path $package 'NOT_INSTALLED.txt'),
 $notice,[Text.UTF8Encoding]::new($false))
New-Item -ItemType Directory -Path (Split-Path $zip -Parent) -Force | Out-Null
if(Test-Path -LiteralPath $zip){Remove-Item -LiteralPath $zip -Force}
Compress-Archive -Path (Join-Path $package '*') -DestinationPath $zip -Force
if(!(Test-Path $zip) -or (Get-Item $zip).Length -lt 1000){
 throw 'Failed to create diagnostics package'
}
Write-Host "Diagnostic archive: $zip"
Write-Host 'No Windows audio endpoints, driver settings or audio services modified.'