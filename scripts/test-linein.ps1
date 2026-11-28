#Requires -Version 5.1
<#
.SYNOPSIS
  Read-only diagnostics of a Windows capture endpoint. No recorded audio is saved.
.DESCRIPTION
  Selects Line In or an explicit capture endpoint. Inspects driver/OS status and
  optionally captures 2 seconds through WASAPI then invokes our APO COM DLL
  inside a separate probe process. Does not attach APO to audiodg or change OS.
#>
[CmdletBinding()]
param(
    [string]$EndpointId,
    [switch]$PreflightOnly,
    [switch]$AsJson
)
$ErrorActionPreference='Stop'
$repo=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$manager=Join-Path $PSScriptRoot 'manage-apo.ps1'
$exe=Join-Path $repo 'build\apo\AuralWeaveAPOLiveProbe.exe'
$all=(& $manager -Action List -AsJson | ConvertFrom-Json)
if(!$EndpointId){
    $matches=@($all | Where-Object {$_.Direction -eq 'Capture' -and $_.Status -eq 'OK' -and $_.Name -match '^Line In\b'})
    if($matches.Count -ne 1){
        throw "Expected exactly one active Line In; found $($matches.Count). Specify exact -EndpointId from manage-apo.ps1 -Action List."
    }
    $EndpointId=$matches[0].InstanceId
}
$selected=@($all | Where-Object {$_.Direction -eq 'Capture' -and $_.InstanceId -ieq $EndpointId})
if($selected.Count -ne 1){throw 'The requested endpoint is not an enumerated capture device.'}
$report=& $manager -Action Preflight -Direction Capture -EndpointId $EndpointId -AsJson | ConvertFrom-Json
if($PreflightOnly){
    if($AsJson){$report|ConvertTo-Json -Depth 8}else{$report|Format-List}
    return
}
if(!(Test-Path $exe)){throw 'Build the APO first using scripts\build-apo.ps1. No audio was opened.'}
# The binary reads at most two seconds of streaming data and discards all
# samples after computing levels. No WAV/file/network output, no playback.
$epId=([string]$EndpointId) -replace '(?i)^SWD\\MMDEVAPI\\',''
Push-Location (Split-Path $exe -Parent)
try{
    $lines=@(& $exe --device-id $epId 2>&1 | ForEach-Object {"$_"})
    $code=$LASTEXITCODE
}finally{Pop-Location}
$result=[pscustomobject]@{
    Endpoint=$report.EndpointName
    Driver=$report.DriverProvider
    DriverVersion=$report.DriverVersion
    ExistingCompositeEffects=$report.CompositeEndpointEffects
    APO_DLL_Signature=$report.LocalDllSignature
    ExperimentalOverrideEligible=$report.ExperimentalOverrideEligible
    AudioEngineActivation='NOT_VERIFIED'
    LiveCaptureExitCode=$code
    LiveCaptureOutput=($lines -join [Environment]::NewLine)
    RecordingSaved=$false
    DeviceModified=$false
}
if($AsJson){$result|ConvertTo-Json -Depth 8}
else{$result|Format-List}
if($code -ne 0){throw "Capture diagnostic blocked (exit $code). The original Windows endpoint configuration has not been changed."}