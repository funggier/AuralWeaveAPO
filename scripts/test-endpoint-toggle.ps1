#Requires -Version 5.1
# Administrator-only, synthetic audio test of per-device ON/OFF. No audio
# endpoint opens and no OEM FX properties are edited. Restores all test values.
[CmdletBinding()]
param([Parameter(Mandatory=$true)][string]$DeviceId)
$ErrorActionPreference='Stop'
$root=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$settings=Join-Path $PSScriptRoot 'AuralWeaveAPO-Settings.ps1'
$testExe=Join-Path $root 'build\apo\AuralWeaveAPOEndpointToggleTests.exe'
$key='HKLM:\SOFTWARE\AuralWeaveAPO'
if(!(Test-Path -LiteralPath $testExe)){throw 'Build the AuralWeaveAPO native tests first.'}
$id=[Security.Principal.WindowsIdentity]::GetCurrent()
if(!([Security.Principal.WindowsPrincipal]$id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){
    throw 'Administrator elevation required for temporarily setting test gain.'
}
$selected=(& $settings -DeviceId $DeviceId -GetStatus | ConvertFrom-Json)
if($selected.Direction -ne 'Capture'){throw 'This regression test currently covers capture devices only.'}
$originalEnabled=[bool]$selected.EnabledPreference
$createdRegistryRoot=!(Test-Path -LiteralPath $key)
if($createdRegistryRoot){New-Item -Path $key -Force|Out-Null}
$originalGain=(Get-Item -LiteralPath $key).GetValue('CaptureGainPercent',$null)
try{
    New-ItemProperty -LiteralPath $key -Name CaptureGainPercent -Value 200 -PropertyType DWord -Force|Out-Null
    & $settings -DeviceId $DeviceId -SetEnabled Off | Out-Null
    & $testExe $DeviceId 1.0
    if($LASTEXITCODE -ne 0){throw 'Disabled APO should be passthrough; test failed.'}
    & $settings -DeviceId $DeviceId -SetEnabled On | Out-Null
    & $testExe $DeviceId 2.0
    if($LASTEXITCODE -ne 0){throw 'Enabled APO should apply test gain; test failed.'}
    Write-Host 'PASS: per-device Enable AuralWeaveAPO ON and OFF alter synthetic DSP as expected.'
}finally{
    & $settings -DeviceId $DeviceId -SetEnabled $(if($originalEnabled){'On'}else{'Off'}) | Out-Null
    if($null -eq $originalGain){
        Remove-ItemProperty -LiteralPath $key -Name CaptureGainPercent -ErrorAction SilentlyContinue
    }else{
        New-ItemProperty -LiteralPath $key -Name CaptureGainPercent -Value $originalGain -PropertyType DWord -Force|Out-Null
    }
    if($createdRegistryRoot){
        # Preserve the endpoint preference state; do not delete user settings.
        # Other AuralWeaveAPO properties are not touched.
    }
    Write-Host 'Previous enable preference and gain were restored. No endpoint effects changed.'
}
