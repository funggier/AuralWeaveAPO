#Requires -Version 5.1
<#
.SYNOPSIS
  Read-only, two-sample verification of the original Realtek Line In APO path.
.DESCRIPTION
  Combines original physical Realtek PnP/extension association, OEM EFX integrity,
  unchanged MMDevice input ID, live audiodg module identity and process-local
  native APO Initialize/LockForProcess/APOProcess counter deltas. No audio
  capture, audio service stop, COM registration or registry changes.
  This is a callback-path verification, NOT a waveform/Discord/OBS test.
#>
[CmdletBinding()]
param([ValidateRange(0,30)][int]$SampleSeconds=3,
      [switch]$AsJson,[string]$ReportPath)
$ErrorActionPreference='Stop'
$repo=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$pnp=Join-Path $env:WINDIR 'System32\pnputil.exe'
$realtekHw='HDAUDIO\FUNC_01&VEN_10EC&DEV_0897&SUBSYS_18491897'
$originalEnd='SWD\MMDEVAPI\{0.0.1.00000000}.{D0A27F27-8F54-4DA7-9CBB-B30667915E18}'
$componentHw='SWC\VEN_AURA&CID_AWAPO'
$extensionName='AuralWeaveAPORealtekTopoSfxCandidate.inf'
$componentName='AuralWeaveAPOComponentIsolated.inf'
$expectedCapture='{ACE16894-1FF3-42B3-88C2-C06BCB64A44B}'
$expectedSignedDll=Join-Path $repo 'build\driver\test-signed-win10-isolated\Component\AuralWeaveAPO.dll'
$expectedDllHash=if(Test-Path -LiteralPath $expectedSignedDll){
  (Get-FileHash -LiteralPath $expectedSignedDll -Algorithm SHA256).Hash
}else{$null}
function Run-Observation {
 $result=(& (Join-Path $PSScriptRoot 'observe-apo-runtime.ps1') -AsJson)|ConvertFrom-Json
 return $result
}
function Get-DriverInventory {
 $lines=@(& $pnp /enum-drivers 2>&1|ForEach-Object{"$_"})
 if($LASTEXITCODE -ne 0){throw 'pnputil /enum-drivers failed'}
 $out=@{}
 $buffer=($lines -join [Environment]::NewLine)
 $regex=[regex]'(?im)^\s*Published Name:\s*(oem[0-9]+\.inf)\s*\r?\n\s*Original Name:\s*([^\r\n]+)\s*$'
 foreach($m in $regex.Matches($buffer)){
   $name=$m.Groups[2].Value.Trim().ToLowerInvariant()
   if(!$out.ContainsKey($name)){$out[$name]=@()}
   $out[$name]+=$m.Groups[1].Value.ToLowerInvariant()
 }
 return $out
}
$before=@(Get-PnpDevice -Class Media -ErrorAction SilentlyContinue |
  Where-Object{$_.InstanceId -like ($realtekHw+'*') -and $_.Status -eq 'OK'})
$device=$null
if($before.Count -eq 1){$device=$before[0]}
$inventory=Get-DriverInventory
$componentPackages=@()
if($inventory.ContainsKey($componentName.ToLowerInvariant())){
  $componentPackages=@($inventory[$componentName.ToLowerInvariant()])
}
$extensionPackages=@()
if($inventory.ContainsKey($extensionName.ToLowerInvariant())){
  $extensionPackages=@($inventory[$extensionName.ToLowerInvariant()])
}
$rawDevices=$false
$realtekExtensions=@()
if($device){
 $details=@(& $pnp /enum-devices /instanceid $device.InstanceId /drivers 2>&1|ForEach-Object{"$_"})
 if($LASTEXITCODE -eq 0){
  $deviceText=$details -join [Environment]::NewLine
  $rawDevices=($deviceText -match '(?im)^\s*Driver Name:\s*oem42\.inf\s*$')
  $realtekExtensions=@([regex]::Matches($deviceText,'(?i)oem[0-9]+\.inf') |
    ForEach-Object{$_.Value.ToLowerInvariant()} |Select-Object -Unique)
 }
}
$childDevices=@()
$childParentPairs=@()
foreach($apodev in @(Get-PnpDevice -Class AudioProcessingObject -ErrorAction SilentlyContinue)){
 try {
  $ids=@((Get-PnpDeviceProperty -InstanceId $apodev.InstanceId -KeyName DEVPKEY_Device_HardwareIds -ErrorAction Stop).Data)
  if($componentHw -in $ids){
    $childDevices+=$apodev
    $parent=try{[string](Get-PnpDeviceProperty -InstanceId $apodev.InstanceId -KeyName DEVPKEY_Device_Parent -ErrorAction Stop).Data}catch{$null}
    $childParentPairs += [pscustomobject]@{ChildId=$apodev.InstanceId;ParentId=$parent}
  }
 } catch{}
}
$audit=(& (Join-Path $PSScriptRoot 'audit-win10-apo-deployment.ps1') -AsJson)|ConvertFrom-Json
$engine=(& (Join-Path $PSScriptRoot 'check-audio-engine.ps1') -AsJson)|ConvertFrom-Json
$obs0=Run-Observation
if($SampleSeconds -gt 0){Start-Sleep -Seconds $SampleSeconds}
$obs1=Run-Observation
$byPid=@{}
foreach($p in @($obs0.Processes)){$byPid[[int]$p.ProcessId]=$p}
$deltas=@()
foreach($p in @($obs1.Processes)){
 $old=$byPid[[int]$p.ProcessId]
 $same=($null -ne $old -and $old.ProbeValid -and $p.ProbeValid -and
     $old.ModuleIsSignedDriverStoreFile -and $p.ModuleIsSignedDriverStoreFile -and
     $expectedDllHash -and $old.ApoDllSha256 -eq $expectedDllHash -and
     $p.ApoDllSha256 -eq $expectedDllHash)
 $initialize=if($same){[long]$p.InitializeCalls-[long]$old.InitializeCalls}else{$null}
 $locked=if($same){[long]$p.LockForProcessCalls-[long]$old.LockForProcessCalls}else{$null}
 $processed=if($same){[long]$p.APOProcessCalls-[long]$old.APOProcessCalls}else{$null}
 $frames=if($same){[long]$p.ValidFrames-[long]$old.ValidFrames}else{$null}
 $deltas += [pscustomobject]@{
   Pid=$p.ProcessId
   ExactAudiodgProcess=($p.ProcessName -ieq 'audiodg')
   ApoDllLoaded=[bool]$p.ApoDllModuleLoaded
   CounterMappingValid=[bool]$same
   InitializeDelta=$initialize
   LockForProcessDelta=$locked
   APOProcessDelta=$processed
   ValidFrameDelta=$frames
   LiveCallbacksConfirmed=($same -and $processed -gt 0 -and $frames -gt 0 -and
      $p.InitializeCalls -gt 0 -and $p.LockForProcessCalls -gt 0)
 }
}
$association=($device -and $rawDevices -and $componentPackages.Count -eq 1 -and
 $extensionPackages.Count -eq 1 -and $extensionPackages[0] -in $realtekExtensions -and
 $childDevices.Count -eq 1)
$callbacks=@($deltas|Where-Object LiveCallbacksConfirmed).Count -gt 0
$report=[pscustomobject][ordered]@{
 Timestamp=(Get-Date).ToString('o')
 ReadOnly=$true
 ProbeSeconds=$SampleSeconds
 OriginalLineInDeviceId=$originalEnd
 OriginalLineInStillSelected=($engine.DeviceId -eq $originalEnd)
 PhysicalRealtekMediaDeviceCount=$before.Count
 PhysicalRealtekMediaDriverUnchanged=$rawDevices
 ComponentDriverStorePublishedNames=$componentPackages
 TopologyExtensionPublishedNames=$extensionPackages
 RealtekDeviceExtensionPublishedNames=$realtekExtensions
 AuralWeaveAudioProcessingObjectChildInstances=@($childDevices|ForEach-Object InstanceId)
 AuralWeaveChildParentLinks=$childParentPairs
 ExpectedSignedComponentDllSha256=$expectedDllHash
 HardwareExtensionAndChildAssociationObserved=[bool]$association
 IsolatedCaptureClassExpected=$expectedCapture
 OriginalRealtekCompositeEfxPreserved=[bool]$audit.Realtek.VendorEfxUnchanged
 RealtekTopologyOriginalVendorPropertiesObserved=[bool]$audit.Realtek.VendorEfxUnchanged
 ProtectedAudioBypassNotEnabled=($engine.ProtectedAudioDGTestBypass -eq 'NOT_SET')
 AudioEngineProcessSnapshotBefore=$obs0.Processes
 AudioEngineProcessSnapshotAfter=$obs1.Processes
 AudioEngineCounterDeltas=$deltas
 AudiodgActualAPOProcessObserved=[bool]$callbacks
 OriginalRealtekDriverAssociationAndAudiodgCallbacksConfirmed=($association -and
   $callbacks -and $audit.Realtek.VendorEfxUnchanged -and
   $engine.DeviceId -eq $originalEnd)
 OriginalPhysicalLineInWaveformCompared=$false
 DiscordOrObsAudioConfirmed=$false
 Note='Callbacks alone cannot prove that DSP changed original Line In samples received by Discord/OBS. Need a controlled real-signal bypass/gain comparison.'
}
if($ReportPath){
 $parent=Split-Path -Parent $ReportPath
 if(!(Test-Path -LiteralPath $parent)){New-Item -ItemType Directory -Path $parent -Force|Out-Null}
 [IO.File]::WriteAllText($ReportPath,($report|ConvertTo-Json -Depth 9),
   [Text.UTF8Encoding]::new($false))
}
if($AsJson){$report|ConvertTo-Json -Depth 9}else{$report|Format-List}
