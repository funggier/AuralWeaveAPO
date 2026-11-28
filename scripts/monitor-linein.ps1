#Requires -Version 5.1
<#
.SYNOPSIS
  Observe an existing Line In meter without starting capture or changing sound.
.DESCRIPTION
  This is read-only: queries IAudioMeterInformation, audiodg.exe PID and
  Windows Audio service. Saves only timestamp/levels/status to CSV. Does not
  record audio. Low peaks do not prove the audio has glitched.
#>
[CmdletBinding()]
param(
 [ValidateRange(1,3600)][int]$Seconds=90,
 [ValidateRange(200,10000)][int]$IntervalMs=1000,
 [string]$EndpointId
)
$ErrorActionPreference='Stop'
$root=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$exe=Join-Path $root 'build\apo\AuralWeaveAPOEndpointMonitor.exe'
if(!(Test-Path -LiteralPath $exe)){throw 'Build monitor first using scripts\build-endpoint-monitor.ps1'}
$all=& (Join-Path $PSScriptRoot 'manage-apo.ps1') -Action List -AsJson|ConvertFrom-Json
if(!$EndpointId) {
 $found=@($all | Where-Object {
  $_.Direction -eq 'Capture' -and $_.Status -eq 'OK' -and
  $_.Name -match '^Line In\b'
 })
 if($found.Count -ne 1){throw 'Specify -EndpointId: unable to uniquely select an active Line In.'}
 $EndpointId=$found[0].InstanceId
}
$choice=@($all|Where-Object {
 $_.Direction -eq 'Capture' -and $_.Status -eq 'OK' -and
 $_.InstanceId -ieq $EndpointId
})
if($choice.Count -ne 1){throw 'Requested endpoint is not an active Windows input.'}
$logDir=Join-Path $root 'build\diagnostics'
New-Item -Path $logDir -ItemType Directory -Force|Out-Null
$timestamp=[DateTime]::Now.ToString('yyyyMMdd-HHmmss-fff')
$log=Join-Path $logDir ("linein-meter-$timestamp.csv")
Write-Host ("Observing input: "+$choice[0].Name)
Write-Host "Log file: $log"
Write-Host "This tool uses only the Windows read-only level meter, no WASAPI capture."
& $exe --device-id $EndpointId --seconds $Seconds --interval-ms $IntervalMs --csv $log
$code=$LASTEXITCODE
if($code -ne 0){throw "Passive monitor exited with code $code. No audio settings changed."}
Write-Host 'No audio sample content was saved; only levels and engine status.'