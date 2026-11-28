#Requires -Version 5.1
<#
.SYNOPSIS
  Read-only Realtek 0897 Line In KS topology SFX co-existence audit.
.DESCRIPTION
  Inspect existing FX\0 and simulate the two *new* property values requested
  by the offline candidate. Never executes pnputil or edits registry.
#>
[CmdletBinding()]
param([switch]$AsJson,[string]$ReportPath)
$ErrorActionPreference='Stop'
$root=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$extension=Join-Path $root 'drivers\win10\AuralWeaveAPORealtekTopoSfxCandidate.inf'
$prefix='HKLM:\SYSTEM\CurrentControlSet\Control\DeviceClasses\{6994ad04-93ef-11d0-a3cc-00a0c9223196}'
$target='VEN_10EC&DEV_0897&SUBSYS_18491897'
$efxName='{D04E05A6-594B-4FB6-A80D-01AF5EED7D1D},15'
$sfxName='{D04E05A6-594B-4FB6-A80D-01AF5EED7D1D},13'
$fxAssociation='{D04E05A6-594B-4FB6-A80D-01AF5EED7D1D},0'
$efxModesName='{D3993A3F-99C2-4402-B5EC-A92A0367664B},7'
$sfxModesName='{D3993A3F-99C2-4402-B5EC-A92A0367664B},5'
$vendor='{AB3B404A-B18F-4b4f-B91F-77F2DE95EB18}'
$capture='{ACE16894-1FF3-42B3-88C2-C06BCB64A44B}'
$default='{C18E2F7E-933D-4965-B7D1-1EEF228D2AF3}'
$speech='{FC1CFC9B-B9D6-4CFA-B5E0-4BB2166878B2}'
$any='{00000000-0000-0000-0000-000000000000}'
$parents=@(Get-ChildItem -LiteralPath $prefix |
  Where-Object{$_.PSChildName -like ('*'+$target+'*')})
if($parents.Count -ne 1){throw 'Expected exactly one Realtek 0897 KS device parent'}
$topo=Join-Path $parents[0].PSPath '#RtLineInTopo_C3\Device Parameters\FX\0'
$wave=Join-Path $parents[0].PSPath '#RtLineInWave_C3\Device Parameters\FX\0'
if(!(Test-Path -LiteralPath $topo)){throw 'Realtek Line In topology FX0 is missing'}
$key=Get-Item -LiteralPath $topo
$values=[ordered]@{}
foreach($name in $key.GetValueNames()){
  $v=$key.GetValue($name)
  $values[$name]=[pscustomobject]@{
    Type=$key.GetValueKind($name).ToString()
    Values=@($v)
  }
}
$key.Close()
$originalEfx=@()
$originalModes=@()
if($values.Contains($efxName)){$originalEfx=@($values[$efxName].Values)}
if($values.Contains($efxModesName)){$originalModes=@($values[$efxModesName].Values)}
$expected=($originalEfx.Count -eq 1 -and $originalEfx[0] -ieq $vendor -and
  $values[$efxName].Type -eq 'MultiString' -and
  $originalModes.Count -eq 2 -and $default -in $originalModes -and
  $speech -in $originalModes -and
  $values[$efxModesName].Type -eq 'MultiString' -and
  $values.Contains($fxAssociation) -and
  $values[$fxAssociation].Values[0] -ieq $any -and
  !$values.Contains($sfxName) -and !$values.Contains($sfxModesName) -and
  !(Test-Path -LiteralPath $wave))
$source=Get-Content -LiteralPath $extension -Raw -Encoding UTF8
$reviewed=($source.Contains('RtLineInTopo_C3') -and
  $source.Contains('0x00010008,%CaptureCLSID%') -and
  $source.Contains('0x00010002,%AUDIO_SIGNALPROCESSINGMODE_DEFAULT%,%AUDIO_SIGNALPROCESSINGMODE_SPEECH%') -and
  !$source.Contains('PKEY_CompositeFX_EndpointEffectClsid') -and
  !$source.Contains('HKR,FX\0,%PKEY_CompositeFX_ModeEffectClsid%'))
$report=[pscustomobject][ordered]@{
  Target='Realtek 0897 exact hardware, RtLineInTopo_C3'
  Timestamp=(Get-Date).ToString('o')
  KsTopologyFxPath=$topo
  ExistingProperties=$values
  ExpectedOriginalVendorProperties=$expected
  ReviewedTopoCandidate=$reviewed
  ProposedNewProperties=[ordered]@{
    ($sfxName)=[pscustomobject]@{Type='MultiString';Values=@($capture);Operation='APPEND'}
    ($sfxModesName)=[pscustomobject]@{Type='MultiString';Values=@($default,$speech);Operation='NOCLOBBER'}
  }
  ExistingVendorEfxWillBeWrittenByInf=$false
  WaveInterfaceWillBeWrittenByInf=$false
  PredictedAddedRegistryValues=2
  SafeToBuildOfflineCandidate=($expected -and $reviewed)
  RealtekDriverBound=$false
  WindowsAudioActivationProven=$false
  Note='Predicted changes are not a real PnP installation. This script never writes to Windows audio settings.'
}
if($ReportPath){
  $folder=Split-Path -Parent $ReportPath
  if(!(Test-Path -LiteralPath $folder)){New-Item -ItemType Directory -Path $folder -Force|Out-Null}
  [IO.File]::WriteAllText($ReportPath,($report|ConvertTo-Json -Depth 8),[Text.UTF8Encoding]::new($false))
}
if($AsJson){$report|ConvertTo-Json -Depth 8}else{$report|Format-List}
if(!$expected -or !$reviewed){throw 'Realtek topology SFX candidate does not meet offline preflight'}
