#Requires -Version 5.1
[CmdletBinding(SupportsShouldProcess=$true,ConfirmImpact='High')]
param(
    [ValidateSet('List','Status','Install','Uninstall','SetGain','SetFilters','GetFilters','Preflight')][string]$Action='List',
    [string]$EndpointId,
    [ValidateSet('Capture','Render')][string]$Direction='Capture',
    [ValidateRange(0,400)][int]$GainPercent=100,
    [string]$DllPath,
    [switch]$ExperimentalEndpointOverride,
    [switch]$AllowUnsigned,
    [switch]$GateEnabled,
    [ValidateRange(0,80)][int]$GateThresholdDb=55,
    [switch]$LimiterEnabled,
    [ValidateRange(0,24)][int]$LimiterCeilingDb=1,
    [switch]$EqEnabled,
    [ValidateSet(3,5,7)][int]$EqBands=3,
    [int[]]$EqDb=@(),
    [switch]$CompressorEnabled,
    [ValidateRange(0,60)][int]$CompressorThresholdDb=18,
    [ValidateRange(10,200)][int]$CompressorRatioX10=30,
    [ValidateRange(1,100)][int]$CompressorAttackMs=10,
    [ValidateRange(10,1000)][int]$CompressorReleaseMs=150,
    [ValidateRange(0,24)][int]$CompressorMakeupDb=0,
    [switch]$AsJson
)
$ErrorActionPreference='Stop'
$root=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
if (!$DllPath) {$DllPath=Join-Path $root 'build\apo\AuralWeaveAPO.dll'}
$installDir=Join-Path $env:ProgramFiles 'AuralWeaveAPO'
$installedDll=Join-Path $installDir 'AuralWeaveAPO.dll'
$stateDir=Join-Path $env:ProgramData 'AuralWeaveAPO'
$statePath=Join-Path $stateDir 'endpoints.json'
$fxValue='{d04e05a6-594b-4fb6-a80d-01af5eed7d1d},7'
$compositeFxValue='{d04e05a6-594b-4fb6-a80d-01af5eed7d1d},15'
$clsids=@{
 Capture='{E47AA197-5291-473D-985C-9221E4AA6381}'
 Render='{4D805E1C-63A6-4E5C-A736-FAB66F339491}'
}
function Is-Admin {
 $id=[Security.Principal.WindowsIdentity]::GetCurrent()
 return ([Security.Principal.WindowsPrincipal]$id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}
function Invoke-Registration([string]$dll,[bool]$unregister) {
 $exe=Join-Path $env:windir 'System32\regsvr32.exe'
 $argsList=if($unregister){@('/u','/s',('"' + $dll + '"'))}
           else{@('/s',('"' + $dll + '"'))}
 $p=Start-Process -FilePath $exe -ArgumentList $argsList -Wait -PassThru -WindowStyle Hidden -ErrorAction Stop
 return [int]$p.ExitCode
}

function Get-Endpoints {
 foreach($dev in @(Get-PnpDevice -Class AudioEndpoint -ErrorAction Stop)) {
  if($dev.InstanceId -match '(?i)^SWD\\MMDEVAPI\\\{0\.0\.([01])\.00000000\}\.(\{[a-f0-9-]{36}\})$') {
   $type=if($Matches[1] -eq '1'){'Capture'}else{'Render'}
   $guid=$Matches[2].ToUpperInvariant()
   $reg="HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\MMDevices\Audio\$type\$guid\FxProperties"
   $fx=$null
   $composite=@()
   $inspection='OK'
   try {
    $key=Get-Item -LiteralPath $reg -ErrorAction Stop
    $fx=$key.GetValue($fxValue,$null)
    $composite=@($key.GetValue($compositeFxValue,$null) | Where-Object {$_})
   } catch {
    $inspection='INACCESSIBLE'
   }
   [pscustomobject]@{
    Name=$dev.FriendlyName;Direction=$type;Status=$dev.Status
    InstanceId=$dev.InstanceId;Guid=$guid;FxPath=$reg;Effect=$fx
    CompositeEffects=$composite;Inspection=$inspection
   }
  }
 }
}
function Select-Endpoint {
 if (!$EndpointId) {throw 'Provide -EndpointId from -Action List.'}
 $items=@(Get-Endpoints | Where-Object {$_.InstanceId -ieq $EndpointId})
 if($items.Count -ne 1){throw 'Endpoint not found.'}
 if($items[0].Direction -ne $Direction){throw 'Endpoint direction mismatch.'}
 if($items[0].Status -ne 'OK'){throw 'Endpoint is not currently active; no changes made.'}
 if($items[0].Inspection -ne 'OK'){throw 'Cannot inspect existing endpoint effects; refusing to change the device.'}
 if(!(Test-Path -LiteralPath $items[0].FxPath)){throw 'Endpoint has no FxProperties key.'}
 return $items[0]
}
function Get-State {
 if(!(Test-Path -LiteralPath $statePath)){return @()}
 $data=Get-Content -LiteralPath $statePath -Raw -Encoding UTF8
 if(!$data){return @()}
 return @(ConvertFrom-Json -InputObject $data)
}
function Set-State($items){
 New-Item -ItemType Directory -Path $stateDir -Force | Out-Null
 $temp="$statePath.tmp"
 [IO.File]::WriteAllText($temp,(ConvertTo-Json -InputObject @($items) -Depth 4),[Text.UTF8Encoding]::new($false))
 Move-Item -LiteralPath $temp -Destination $statePath -Force
}
if($Action -eq 'List'){
 $devices=@(Get-Endpoints | Select-Object Name,Direction,Status,InstanceId,Effect,CompositeEffects,Inspection)
 if($AsJson){ConvertTo-Json -InputObject $devices -Depth 4}
 else{$devices | Format-List}
 return
}
if($Action -eq 'Status'){
 $reports=@(Get-State)
 $status=[pscustomobject]@{
  InstalledDll=(Test-Path -LiteralPath $installedDll)
  CaptureClassRegistered=(Test-Path -LiteralPath ('HKLM:\SOFTWARE\Classes\CLSID\'+$clsids.Capture))
  RenderClassRegistered=(Test-Path -LiteralPath ('HKLM:\SOFTWARE\Classes\CLSID\'+$clsids.Render))
  RecordedEndpoints=$reports
  AudioEngineActivation='NOT_VERIFIED'
 }
 if($AsJson){ConvertTo-Json -InputObject $status -Depth 8}
 else{$status | Format-List}
 return
}
if($Action -eq 'GetFilters'){
 $key='HKLM:\SOFTWARE\AuralWeaveAPO'
 $record=[ordered]@{ Direction=$Direction;GainPercent=100;GateEnabled=0;GateThresholdDb=55;EqEnabled=0;EqBands=3;EqDb=@(0,0,0,0,0,0,0);CompressorEnabled=0;CompressorThresholdDb=18;CompressorRatioX10=30;CompressorAttackMs=10;CompressorReleaseMs=150;CompressorMakeupDb=0;LimiterEnabled=0;LimiterCeilingDb=1 }
 if(Test-Path -LiteralPath $key){
  foreach($name in @('GainPercent','GateEnabled','GateThresholdDb','EqEnabled','EqBands','CompressorEnabled','CompressorThresholdDb','CompressorRatioX10','CompressorAttackMs','CompressorReleaseMs','CompressorMakeupDb','LimiterEnabled','LimiterCeilingDb')){
   $property=$Direction+$name
   try{$record[$name]=[int](Get-ItemPropertyValue -LiteralPath $key -Name $property -ErrorAction Stop)}catch{}
  }
  $bands=@()
  foreach($n in 1..7){
   $offset=12
   try{$offset=[int](Get-ItemPropertyValue -LiteralPath $key -Name ("$($Direction)EqBand$($n)Offset") -ErrorAction Stop)}catch{}
   $bands+=($offset-12)
  }
  $record.EqDb=$bands
 }
 $config=[pscustomobject]$record
 if($AsJson){ConvertTo-Json -InputObject $config -Depth 4}
 else{$config|Format-List}
 return
}
if($Action -eq 'Preflight'){
 $ep=Select-Endpoint
 $parent=$null
 $hardwareIds=@()
 $driverInf=$null
 $provider=$null
 $driverVersion=$null
 try {
  $parent=(Get-PnpDeviceProperty -InstanceId $ep.InstanceId -KeyName DEVPKEY_Device_Parent -ErrorAction Stop).Data
  $hardwareIds=@((Get-PnpDeviceProperty -InstanceId $parent -KeyName DEVPKEY_Device_HardwareIds -ErrorAction Stop).Data)
  $driverInf=(Get-PnpDeviceProperty -InstanceId $parent -KeyName DEVPKEY_Device_DriverInfPath -ErrorAction Stop).Data
  $provider=(Get-PnpDeviceProperty -InstanceId $parent -KeyName DEVPKEY_Device_DriverProvider -ErrorAction Stop).Data
  $driverVersion=(Get-PnpDeviceProperty -InstanceId $parent -KeyName DEVPKEY_Device_DriverVersion -ErrorAction Stop).Data
 } catch {
  Write-Warning 'Physical parent driver metadata incomplete; check Device Manager for INF-compatible hardware identifiers.'
 }
 $sig='DLL_NOT_BUILT'
 if(Test-Path -LiteralPath $DllPath){$sig=[string](Get-AuthenticodeSignature -LiteralPath $DllPath).Status}
 $hasComposite=@($ep.CompositeEffects).Count -gt 0
 $hasDirect=!!$ep.Effect
 $report=[pscustomobject]@{
  EndpointName=$ep.Name
  EndpointId=$ep.InstanceId
  Direction=$ep.Direction
  DriverParent=$parent
  DriverHardwareIds=$hardwareIds
  DriverInf=$driverInf
  DriverProvider=$provider
  DriverVersion=$driverVersion
  DirectEndpointEffect=$ep.Effect
  CompositeEndpointEffects=$ep.CompositeEffects
  LocalDllSignature=$sig
  ExperimentalOverrideEligible=(!$hasDirect -and !$hasComposite -and $ep.Inspection -eq 'OK')
  OfficialSignedInfDeployment='NOT_IMPLEMENTED'
  RuntimeAudioEngineActivation='NOT_VERIFIED'
  Notes='Read-only inspection. No device settings changed. Microsoft-supported deployment requires an appropriately signed device-specific driver package.'
 }
 if($AsJson){ConvertTo-Json -InputObject $report -Depth 6}
 else{$report | Format-List}
 return
}

if(!(Is-Admin)){throw 'Run an elevated PowerShell window as Administrator. No changes made.'}
if($Action -eq 'SetFilters'){
 if($EqDb.Count -eq 0){$EqDb=@(0,0,0,0,0,0,0)}
 if($EqDb.Count -gt 7){throw 'EQ supports at most 7 band gain values.'}
 foreach($db in $EqDb){if($db -lt -12 -or $db -gt 12){throw 'Each EQ band must be between -12 and +12 dB.'}}
 $key='HKLM:\SOFTWARE\AuralWeaveAPO'
 if($PSCmdlet.ShouldProcess($key,"Configure $Direction Gain/Gate/EQ/Compressor/Limiter for new audio streams")){
  New-Item -Path $key -Force | Out-Null
  $properties=@{
   GainPercent=$GainPercent
   GateEnabled=[int]$GateEnabled.IsPresent
   GateThresholdDb=$GateThresholdDb
   EqEnabled=[int]$EqEnabled.IsPresent
   EqBands=$EqBands
   CompressorEnabled=[int]$CompressorEnabled.IsPresent
   CompressorThresholdDb=$CompressorThresholdDb
   CompressorRatioX10=$CompressorRatioX10
   CompressorAttackMs=$CompressorAttackMs
   CompressorReleaseMs=$CompressorReleaseMs
   CompressorMakeupDb=$CompressorMakeupDb
   LimiterEnabled=[int]$LimiterEnabled.IsPresent
   LimiterCeilingDb=$LimiterCeilingDb
  }
  foreach($entry in $properties.GetEnumerator()){
   New-ItemProperty -Path $key -Name ($Direction+$entry.Key) -Value $entry.Value -PropertyType DWord -Force|Out-Null
  }
  for($n=1;$n -le 7;$n++){
   $gain=if($n -le $EqDb.Count){$EqDb[$n-1]}else{0}
   New-ItemProperty -Path $key -Name ("$($Direction)EqBand$($n)Offset") -Value ([int]($gain+12)) -PropertyType DWord -Force | Out-Null
  }
  Write-Host 'Filter configuration saved. Close/reopen capture/render clients to reload their APO instances.'
 }
 return
}
if($Action -eq 'SetGain'){
 $key='HKLM:\SOFTWARE\AuralWeaveAPO'
 if($PSCmdlet.ShouldProcess($key,"Set $Direction gain to $GainPercent percent")){
  New-Item -Path $key -Force | Out-Null
  New-ItemProperty -Path $key -Name ($Direction+'GainPercent') -PropertyType DWord -Value $GainPercent -Force | Out-Null
  Write-Host 'New audio streams pick up the new gain; close/reopen the client.'
 }
 return
}
$endpoint=Select-Endpoint
$all=@(Get-State | Where-Object {$_})
$matches=@($all | Where-Object {$_.InstanceId -ieq $endpoint.InstanceId})
$clsid=$clsids[$Direction]
if($Action -eq 'Install'){
 if(!$ExperimentalEndpointOverride){throw 'Explicit -ExperimentalEndpointOverride is required. Endpoint registry override is not a supported Microsoft deployment.'}
 if(!(Test-Path -LiteralPath $DllPath)){throw "Build DLL first: $DllPath"}
 $signature=Get-AuthenticodeSignature -LiteralPath $DllPath
 if($signature.Status -ne 'Valid'){
  if(!$AllowUnsigned){throw 'Unsigned DLL. Supply a trusted signed DLL or explicitly use -AllowUnsigned for local experimentation.'}
  Write-Warning 'Unsigned APO may be rejected by Protected Audio. Windows security settings will NOT be disabled.'
 }
 if($endpoint.Effect -and $endpoint.Effect -ine $clsid){throw "Existing vendor EFX $($endpoint.Effect); refusing to replace it."}
 if(@($endpoint.CompositeEffects).Count){
  throw "Existing Composite Endpoint Effects detected on $($endpoint.Name). Refusing unsupported override to preserve the audio driver's signal path."
 }
 if($matches.Count){throw 'Endpoint already recorded; uninstall first.'}
 if(!$PSCmdlet.ShouldProcess($endpoint.Name,'Register COM DLL and attach experimental endpoint EFX')){return}
 New-Item -ItemType Directory -Path $stateDir -Force | Out-Null
 $backup=Join-Path $stateDir ("backup-$($Direction.ToLowerInvariant())-$($endpoint.Guid.Trim('{}')).reg")
 $regExePath=$endpoint.FxPath.Replace('HKLM:','HKEY_LOCAL_MACHINE')
 & reg.exe export $regExePath $backup /y | Out-Null
 if($LASTEXITCODE -ne 0 -or !(Test-Path $backup)){throw 'FxProperties backup failed; no endpoint change.'}
 try{
  New-Item -ItemType Directory -Path $installDir -Force | Out-Null
  if(Test-Path -LiteralPath $installedDll){
   if((Get-FileHash $installedDll).Hash -ne (Get-FileHash $DllPath).Hash){throw 'Installed DLL is different. Uninstall endpoints before upgrading.'}
  }else{Copy-Item -LiteralPath $DllPath -Destination $installedDll -ErrorAction Stop}
  $regExit=Invoke-Registration $installedDll $false
  if($regExit -ne 0){throw "COM registration failed: $regExit"}
  New-ItemProperty -LiteralPath $endpoint.FxPath -Name $fxValue -PropertyType String -Value $clsid -Force -ErrorAction Stop | Out-Null
  $all += [pscustomobject]@{InstanceId=$endpoint.InstanceId;Direction=$Direction;Guid=$endpoint.Guid;Backup=$backup;Clsid=$clsid}
  Set-State $all
  Write-Warning 'Experimental EFX attached. Close/reopen apps or reboot to try it. Success in reg.exe is not proof that Windows loaded the APO.'
 }catch{
  if(!$endpoint.Effect){
   try{Remove-ItemProperty -LiteralPath $endpoint.FxPath -Name $fxValue -ErrorAction SilentlyContinue}catch{}
  }
  if($endpoint.Effect){
   try{New-ItemProperty -LiteralPath $endpoint.FxPath -Name $fxValue -PropertyType String -Value $endpoint.Effect -Force | Out-Null}catch{}
  }
  throw
 }
 return
}
if($Action -eq 'Uninstall'){
 if($matches.Count -ne 1){throw 'No installation record for this endpoint.'}
 if($endpoint.Effect -ine $clsid){throw 'Endpoint EFX was changed externally. Refusing to touch it.'}
 if(!$PSCmdlet.ShouldProcess($endpoint.Name,'Detach our EFX; unregister DLL if last endpoint')){return}
 Remove-ItemProperty -LiteralPath $endpoint.FxPath -Name $fxValue -ErrorAction Stop
 $left=@($all | Where-Object {$_.InstanceId -ine $endpoint.InstanceId})
 Set-State $left
 if($left.Count -eq 0 -and (Test-Path $installedDll)){
  if(Test-Path -LiteralPath (Join-Path $stateDir 'com-only.json')){
   Write-Host 'COM-only registration owns the DLL; leave it installed.'
  }else{
   $unregExit=Invoke-Registration $installedDll $true
   if($unregExit -ne 0){Write-Warning "COM unregister failed (code $unregExit); DLL left in place."}
   else{try{Remove-Item -LiteralPath $installedDll -ErrorAction Stop}catch{Write-Warning 'DLL is locked by Windows; remove after reboot.'}}
  }
 }
 Write-Host 'Our EFX detached; other device effects were not overwritten.'
}