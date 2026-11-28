#Requires -Version 5.1
<#
.SYNOPSIS
  Inspect a PnP-installed synthetic Windows 10 APO class HKR and DLL.
.DESCRIPTION
  Resolves the exact unique ROOT lab hardware ID and PnP driver key. Checks
  device-scoped COM + AudioEngine registry and test-signed driver-store DLL.
  Read-only. Does not open audio or imply audiodg processing.
#>
[CmdletBinding()]
param([switch]$AsJson,[string]$ReportPath)
$ErrorActionPreference='Stop'
$repo=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$hwid='ROOT\AURALWEAVEAPO_PNP_LAB_20261128'
$clsids=@('{ACE16894-1FF3-42B3-88C2-C06BCB64A44B}',
          '{6A4F36AC-3383-408D-9CE4-53B6C350C8AF}')
$devices=@()
foreach($d in @(Get-PnpDevice -Class AudioProcessingObject -ErrorAction SilentlyContinue)){
 try{
  $ids=@((Get-PnpDeviceProperty -InstanceId $d.InstanceId -KeyName DEVPKEY_Device_HardwareIds -ErrorAction Stop).Data)
  if($hwid -in $ids){$devices+=$d}
 }catch{}
}
if($devices.Count -ne 1){throw "Expected exactly one owned synthetic APO devnode, found $($devices.Count)"}
$id=$devices[0].InstanceId
$driverName=[string](Get-PnpDeviceProperty -InstanceId $id -KeyName DEVPKEY_Device_Driver -ErrorAction Stop).Data
$published=[string](Get-PnpDeviceProperty -InstanceId $id -KeyName DEVPKEY_Device_DriverInfPath -ErrorAction Stop).Data
if($driverName -notmatch '^\{5989fce8-9cd0-467d-8a6a-5419e31529d4\}\\\d{4}$'){
 throw 'Driver registry key not in the expected APO class'
}
$keyPath='HKLM:\SYSTEM\CurrentControlSet\Control\Class\'+$driverName
$original=(& (Join-Path $PSScriptRoot 'audit-win10-apo-deployment.ps1') -AsJson)|ConvertFrom-Json
$captures=@()
$allValid=$true
$legacy=@('{E47AA197-5291-473D-985C-9221E4AA6381}',
          '{4D805E1C-63A6-4E5C-A736-FAB66F339491}')
foreach($oldClass in $legacy){
 if(Test-Path -LiteralPath (Join-Path $keyPath ('Classes\CLSID\'+$oldClass))){
   throw 'Isolated PnP class incorrectly registered a legacy global CLSID'
 }
}
$sourceDll=Join-Path $repo 'build\driver\test-signed-win10-isolated\PnpLab\AuralWeaveAPO.dll'
$originalHash=(Get-FileHash -LiteralPath $sourceDll -Algorithm SHA256).Hash
foreach($clsid in $clsids){
 $comKey=Join-Path $keyPath ('Classes\CLSID\'+$clsid+'\InProcServer32')
 $audioKey=Join-Path $keyPath ('AudioEngine\AudioProcessingObjects\'+$clsid)
 $com=if(Test-Path -LiteralPath $comKey){Get-Item -LiteralPath $comKey}else{$null}
 $audio=if(Test-Path -LiteralPath $audioKey){Get-Item -LiteralPath $audioKey}else{$null}
 $dllPath=if($com){[string]$com.GetValue('')}else{$null}
 $signed=$null
 $hash=$null
 if($dllPath -and (Test-Path -LiteralPath $dllPath)){
  $signed=(Get-AuthenticodeSignature -LiteralPath $dllPath).Status.ToString()
  $hash=(Get-FileHash -LiteralPath $dllPath -Algorithm SHA256).Hash
 }
 $ok=($dllPath -like '*\DriverStore\FileRepository\*\AuralWeaveAPO.dll' -and
    $signed -eq 'Valid' -and $hash -eq $originalHash -and
    $com.GetValue('ThreadingModel') -eq 'Both' -and
    $audio -and [int]$audio.GetValue('MajorVersion') -eq 1 -and
    [int]$audio.GetValue('NumAPOInterfaces') -eq 1)
 if(!$ok){$allValid=$false}
 $captures += [pscustomobject]@{
  CLSID=$clsid;DeviceComRegistryPath=$comKey
  DeviceAudioEngineRegistryPath=$audioKey
  InprocServerPath=$dllPath;Sha256=$hash
  Authenticode=$signed
  ClassRegistrationVerified=[bool]$ok
 }
 if($com){$com.Close()}
 if($audio){$audio.Close()}
}
$report=[pscustomobject][ordered]@{
  InspectedAt=(Get-Date).ToString('o')
  SyntheticHardwareId=$hwid
  InstanceId=$id
  PublishedDriver=$published
  DriverRegistryPath=$keyPath
  CaptureAndRender=$captures
  DeviceScopedCOMAndDllValid=$allValid
  OriginalRealtekEFXPreserved=[bool]$original.Realtek.VendorEfxUnchanged
  OriginalGlobalCOMOnlyOwned=[bool]$original.ComOnlyOwnershipStateMatches
  AudiodgApoLoaded=[bool]$original.ApoLoadedInAudioDg
  RealtekDeviceNotBound=$true
  AudioEngineProcessingVerified=$false
}
if($ReportPath){
 $parent=Split-Path -Parent $ReportPath
 if(!(Test-Path $parent)){New-Item -ItemType Directory -Path $parent -Force|Out-Null}
 [IO.File]::WriteAllText($ReportPath,($report|ConvertTo-Json -Depth 8),[Text.UTF8Encoding]::new($false))
}
if($AsJson){$report|ConvertTo-Json -Depth 8}else{$report|Format-List}
if(!$allValid -or !$report.OriginalRealtekEFXPreserved -or !$report.OriginalGlobalCOMOnlyOwned){
 throw 'PnP HKR registration or original audio safety validation failed'
}
