#Requires -Version 5.1
<#
.SYNOPSIS
  Read-only pre-install transaction plan for the ORIGINAL Realtek Line In.
.DESCRIPTION
  Captures build hashes, original Realtek PnP binding, OEM extension identities,
  backed-up driver inventory, kernel/COM/effects gates, setupapi log cursor,
  and current audiodg callback state. Does not install, uninstall, stage,
  change a registry key, open a capture stream, or restart services.
  NO LIVE BIND ACTION IS PROVIDED UNTIL THE PHYSICAL ROLLBACK IS PROVEN.
#>
[CmdletBinding()]
param([switch]$AsJson,[string]$ReportPath)
$ErrorActionPreference='Stop'
$root=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$exact='HDAUDIO\FUNC_01&VEN_10EC&DEV_0897&SUBSYS_18491897'
$captures=(& (Join-Path $PSScriptRoot 'test-win10-isolated-packages.ps1') -AsJson)|ConvertFrom-Json
$rollback=(& (Join-Path $PSScriptRoot 'test-win10-pnp-rollback.ps1') -AsJson)|ConvertFrom-Json
$original=(& (Join-Path $PSScriptRoot 'audit-win10-apo-deployment.ps1') -AsJson)|ConvertFrom-Json
$observer=(& (Join-Path $PSScriptRoot 'prove-realtek-apo-processing.ps1') -SampleSeconds 0 -AsJson)|ConvertFrom-Json
$os=Get-CimInstance Win32_OperatingSystem
$device=@(Get-PnpDevice -Class Media -ErrorAction SilentlyContinue|
 Where-Object{$_.InstanceId -like ($exact+'*') -and $_.Status -eq 'OK'})
$driverDetails=@()
if($device.Count -eq 1){
  $driverDetails=@(& (Join-Path $env:WINDIR 'System32\pnputil.exe') /enum-devices /instanceid $device[0].InstanceId /drivers 2>&1 |ForEach-Object{"$_"})
}
$driverText=$driverDetails -join [Environment]::NewLine
$oldExtension=(@('oem12.inf','oem26.inf')|Where-Object{$_ -in @($observer.RealtekDeviceExtensionPublishedNames)})
$oemUntouched=($original.Realtek.VendorEfxUnchanged -and
 $original.ComOnlyOwnershipStateMatches -and $observer.OriginalLineInStillSelected -and
 $oldExtension.Count -eq 2 -and $driverText -match '(?im)^\s*Driver Name:\s*oem42\.inf\s*$')
$firstPartyApoinf=Join-Path $root 'build\driver\test-signed-win10-isolated\Component\AuralWeaveAPOComponentIsolated.inf'
$thirdPartyExtension=Join-Path $root 'build\driver\test-signed-win10-isolated\RealtekTopoSfxCandidate\AuralWeaveAPORealtekTopoSfxCandidate.inf'
$signedApo=Join-Path $root 'build\driver\test-signed-win10-isolated\Component\AuralWeaveAPO.dll'
$cursorPath=Join-Path $env:WINDIR 'INF\setupapi.dev.log'
$cursorFile=Get-Item -LiteralPath $cursorPath -ErrorAction SilentlyContinue
$setupapi=[pscustomobject]@{
 Path=$cursorPath
 Exists=($null -ne $cursorFile)
 LengthBefore=if($cursorFile){[long]$cursorFile.Length}else{$null}
 LastWriteTimeBefore=if($cursorFile){$cursorFile.LastWriteTime.ToString('o')}else{$null}
}
$backupRoot=Join-Path $root 'build\driver\realtek-activation-backup'
$folders=@(Get-ChildItem -LiteralPath $backupRoot -Directory -ErrorAction SilentlyContinue|Sort-Object Name -Descending)
$latest=if($folders.Count){Join-Path $folders[0].FullName 'manifest.json'}else{$null}
$man=if($latest -and (Test-Path -LiteralPath $latest)){
  Get-Content -LiteralPath $latest -Raw -Encoding UTF8|ConvertFrom-Json
}else{$null}
$pub=@('oem12.inf','oem26.inf','oem42.inf','oem43.inf')
$backedUp=$false
if($man){
  $seen=@($man.OriginalDriverPkgs|ForEach-Object PublishedName)
  $backedUp=@($pub|Where-Object{$_ -in $seen}).Count -eq $pub.Count
}
$physicalBaseline=($captures.Passed -and $rollback.Passed -and $oemUntouched -and
 $backedUp -and $original.RunningKernelTestSigningActive -and
 $observer.ProtectedAudioBypassNotEnabled -and
 $device.Count -eq 1 -and @($original.AudiodgPids).Count -gt 0)
$paths=[ordered]@{}
foreach($pair in @(@('IsolatedComponentInf',$firstPartyApoinf),
                    @('TopologyExtensionInf',$thirdPartyExtension),
                    @('IsolatedNativeDll',$signedApo))){
  $file=$pair[1]
  $paths[$pair[0]]=[pscustomobject]@{
    Path=$file
    Present=(Test-Path -LiteralPath $file)
    Sha256=if(Test-Path -LiteralPath $file){(Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash}else{$null}
    Authenticode=if(Test-Path -LiteralPath $file){(Get-AuthenticodeSignature -LiteralPath $file).Status.ToString()}else{$null}
  }
}
$blockers=@()
if(!$physicalBaseline){$blockers+='Offline or original Realtek safety gates are incomplete'}
$blockers+='No validated physical Realtek extension bind/unbind transaction with autonomous rollback and reboot recovery'
$blockers+='No original Line In audio-waveform bypass/gain A/B proof; audiodg APOProcess currently not active'
$blockers+='Windows 10 production shipping-label guidance specifies Class=SoftwareComponent, while this lab uses AudioProcessingObject'
$report=[pscustomobject][ordered]@{
 Created=(Get-Date).ToString('o')
 RepoHead=(& git -C $root rev-parse HEAD).Trim()
 WindowsBuild=$os.BuildNumber
 OriginalRealtekPnpInstanceId=if($device.Count -eq 1){$device[0].InstanceId}else{$null}
 OriginalEndpointId=$observer.OriginalLineInDeviceId
 OriginalRealtekDriverInfo=$driverDetails
 OriginalRealtekEfx=$original.Realtek.EndpointCompositeEfx
 OEMEffectsPreserved=[bool]$oemUntouched
 OEMDriverPackagesExpected=$pub
 LatestOEMBackupManifest=$latest
 BackupManifestContainsAllFourPackages=[bool]$backedUp
 SetupApiLogCursor=$setupapi
 BuildArtifacts=$paths
 OriginalAudiodgProcessIds=@($original.AudiodgPids)
 CurrentAudiodgApoProcessObserved=[bool]$observer.AudiodgActualAPOProcessObserved
 IsolatedPackageSafetyChecks=$captures.ChecksTotal
 IsolatedPackageSafetyPass=[bool]$captures.Passed
 SyntheticPnpRollbackChecks=$rollback.Total
 SyntheticPnpRollbackPass=[bool]$rollback.Passed
 BaselineReadyForControlledTestDesign=[bool]$physicalBaseline
 CanBindRealtekAutomatically=$false
 Blockers=$blockers
 RegOrPnpOrAudioModified=$false
 Note='Snapshot only. Physical driver install needs an independently tested rollback and protected audio/stream health validation. Never delete OEM oem12/oem26/oem42/oem43.'
}
if($ReportPath){
 $parent=Split-Path -Parent $ReportPath
 if(!(Test-Path -LiteralPath $parent)){New-Item -ItemType Directory -Path $parent -Force|Out-Null}
 [IO.File]::WriteAllText($ReportPath,($report|ConvertTo-Json -Depth 10),[Text.UTF8Encoding]::new($false))
}
if($AsJson){$report|ConvertTo-Json -Depth 10}else{$report|Format-List}
if(!$physicalBaseline){throw 'Read-only physical Realtek baseline failed, see report'}
