#Requires -Version 5.1
<#
.SYNOPSIS
  Summarize a passive Line In meter CSV. Audio samples are never recorded.
#>
[CmdletBinding()]
param([string]$Path,[switch]$AsJson)
$ErrorActionPreference='Stop'
$root=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
if(!$Path){
 $latest=Get-ChildItem -Path (Join-Path $root 'build\diagnostics') -Filter 'linein-meter-*.csv' -File -ErrorAction SilentlyContinue |
  Sort-Object LastWriteTime -Descending|Select-Object -First 1
 if(!$latest){throw 'No Line In meter CSV found in build\diagnostics.'}
 $Path=$latest.FullName
}
$full=(Resolve-Path -LiteralPath $Path).Path
$rows=@(Import-Csv -LiteralPath $full)
if(!$rows.Count){throw 'The meter CSV is empty.'}
$required=@('local_timestamp','peak_amplitude','peak_dbfs','audiodg_pid',
 'audio_service_running','meter_status','possible_silence','engine_pid_changed')
foreach($column in $required){
 if(!($rows[0].PSObject.Properties.Name -contains $column)){
  throw "CSV has no $column field."
 }
}
$valid=@($rows|Where-Object meter_status -eq 'OK')
$levels=@($valid|ForEach-Object {
 [double]::Parse($_.peak_dbfs,[Globalization.CultureInfo]::InvariantCulture)
})
$changes=@($rows|Where-Object engine_pid_changed -eq '1')
$silent=@($rows|Where-Object possible_silence -eq '1')
$stopped=@($rows|Where-Object audio_service_running -ne '1')
$unavailable=@($rows|Where-Object meter_status -ne 'OK')
$range=if($levels.Count){
 $measured=$levels|Measure-Object -Minimum -Maximum -Average
 [ordered]@{MinDbFS=[math]::Round($measured.Minimum,2)
             MaxDbFS=[math]::Round($measured.Maximum,2)
             AvgDbFS=[math]::Round($measured.Average,2)}
}else{[ordered]@{MinDbFS=$null;MaxDbFS=$null;AvgDbFS=$null}}
$summary=[pscustomobject][ordered]@{
 Path=$full
 FirstSample=$rows[0].local_timestamp
 LastSample=$rows[-1].local_timestamp
 Samples=$rows.Count
 MeterSamplesValid=$valid.Count
 MeterUnavailableSamples=$unavailable.Count
 PeakLevelMinDbFS=$range.MinDbFS
 PeakLevelMaxDbFS=$range.MaxDbFS
 PeakLevelAverageDbFS=$range.AvgDbFS
 AudioEnginePidChanges=$changes.Count
 AudioEngineChangeTimestamps=@($changes|ForEach-Object{$_.local_timestamp})
 WindowsAudioNotRunningSamples=$stopped.Count
 LowPeakSamples=$silent.Count
 AnyAudioDropoutConfirmed=$false
 Note='Low endpoint meter levels alone cannot prove a dropout; correlate with what the user heard. No audio waveform samples were saved.'
}
if($AsJson){$summary|ConvertTo-Json -Depth 5}else{$summary|Format-List}
