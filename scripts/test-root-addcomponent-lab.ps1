#Requires -Version 5.1
<#
.SYNOPSIS
  Exercise Windows AddComponent PnP child creation on a synthetic ROOT-only parent.
.DESCRIPTION
  Component INF is staged without /install, a known synthetic ROOT parent is
  installed, then a signed Extension INF matching ONLY that ROOT HWID is
  installed with /install. Observe whether Windows enumerates the actual
  SWC\VEN_AURA&CID_AWAPO APO child, its PnP driver and parent relationship.
  On every exit, rollback ONLY owned lab packages and root/child devnodes.
  Never touch Realtek driver, OEM effects, global COM, audiodg, audio services,
  protected audio settings or exclusive/shared capture streams.
#>
[CmdletBinding(SupportsShouldProcess=$true,ConfirmImpact='High')]
param([ValidateSet('Plan','Run','Recover')][string]$Action='Plan',[switch]$AsJson)
$ErrorActionPreference='Stop'
$repo=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$base='ROOT\AURALWEAVEAPO_PNP_LAB_20261128'
$childHw='SWC\VEN_AURA&CID_AWAPO'
$extInf=Join-Path $repo 'build\driver\test-signed-win10-isolated\RootChildLinkLab\AuralWeaveAPORootChildLinkLab.inf'
$extCat=Join-Path (Split-Path -Parent $extInf) 'AuralWeaveAPORootChildLinkLab.cat'
$rootScript=Join-Path $PSScriptRoot 'pnp-isolated-apo-lab.ps1'
$componentScript=Join-Path $PSScriptRoot 'isolated-apo-store-lab.ps1'
$pnp=Join-Path $env:WINDIR 'System32\pnputil.exe'
$journal=Join-Path $env:ProgramData 'AuralWeaveAPO\root-addcomponent-lab.json'
$folder=Join-Path $repo 'build\driver\root-addcomponent-lab'
$log=Join-Path $folder 'events.log'
function Log([string]$phase,[string]$message){
 New-Item -ItemType Directory -Force -Path $folder|Out-Null
 [IO.File]::AppendAllText($log,('['+(Get-Date).ToString('o')+'] '+$phase+' '+$message+[Environment]::NewLine),
  [Text.UTF8Encoding]::new($false))
}
function Read-State {
 if(!(Test-Path -LiteralPath $journal)){return $null}
 return Get-Content -LiteralPath $journal -Raw -Encoding UTF8|ConvertFrom-Json
}
function Save-State($state){
 $parent=Split-Path -Parent $journal
 New-Item -ItemType Directory -Force -Path $parent|Out-Null
 $tmp=$journal+'.tmp'
 [IO.File]::WriteAllText($tmp,($state|ConvertTo-Json -Depth 8),[Text.UTF8Encoding]::new($false))
 Move-Item -LiteralPath $tmp -Destination $journal -Force
}
function StatusOf([string]$script){
 return ((& $script -Action Status -AsJson)|ConvertFrom-Json)
}
function List-Extension {
 $out=@(& $pnp /enum-drivers 2>&1|ForEach-Object{"$_"})
 if($LASTEXITCODE -ne 0){throw 'Cannot inspect driver store'}
 $regex=[regex]'(?im)^\s*Published Name:\s*(oem[0-9]+\.inf)\s*\r?\n\s*Original Name:\s*AuralWeaveAPORootChildLinkLab\.inf\s*$'
 return @($regex.Matches(($out -join [Environment]::NewLine))|
  ForEach-Object{$_.Groups[1].Value.ToLowerInvariant()}|Select-Object -Unique)
}
function Get-Children {
 $devices=@()
 foreach($d in (@(Get-PnpDevice -Class AudioProcessingObject -ErrorAction SilentlyContinue) +
               @(Get-PnpDevice -Class SoftwareComponent -ErrorAction SilentlyContinue))){
  if(!$d.InstanceId){continue}
  try {
   $ids=@((Get-PnpDeviceProperty -InstanceId $d.InstanceId -KeyName DEVPKEY_Device_HardwareIds -ErrorAction Stop).Data)
   if($childHw -notin $ids){continue}
   $parent=try{[string](Get-PnpDeviceProperty -InstanceId $d.InstanceId -KeyName DEVPKEY_Device_Parent -ErrorAction Stop).Data}catch{$null}
   $inf=try{[string](Get-PnpDeviceProperty -InstanceId $d.InstanceId -KeyName DEVPKEY_Device_DriverInfPath -ErrorAction Stop).Data}catch{$null}
   $devices += [pscustomobject]@{
     InstanceId=$d.InstanceId
     Status=$d.Status
     PnpClass=$d.PnpClass
     Parent=$parent
     PublishedInf=$inf
   }
  }catch{}
 }
 return @($devices)
}
function Root-Status { return (StatusOf $rootScript) }
function Component-Status { return (StatusOf $componentScript) }
function Assert-Audio {
 $a=(& (Join-Path $PSScriptRoot 'audit-win10-apo-deployment.ps1') -AsJson)|ConvertFrom-Json
 $e=(& (Join-Path $PSScriptRoot 'check-audio-engine.ps1') -AsJson)|ConvertFrom-Json
 if(!$a.Realtek.VendorEfxUnchanged -or !$a.ComOnlyOwnershipStateMatches -or
  $e.ProtectedAudioDGTestBypass -ne 'NOT_SET' -or
  !$a.RunningKernelTestSigningActive -or @($a.AudiodgPids).Count -eq 0){
  throw 'Original Realtek / protected audio / COM safety gate failed'
 }
 return $a
}
function Validate-Extension {
 if(!(Test-Path -LiteralPath $extInf) -or !(Test-Path -LiteralPath $extCat)){
  throw 'Signed synthetic ROOT AddComponent extension missing'
 }
 if((Get-AuthenticodeSignature -LiteralPath $extCat).Status -ne 'Valid'){
  throw 'ROOT AddComponent catalog unsigned or untrusted'
 }
 $source=Get-Content -LiteralPath $extInf -Raw -Encoding UTF8
 if(!$source.Contains($base) -or !$source.Contains('ComponentIDs = VEN_AURA&CID_AWAPO') -or
  $source -match '(?im)^[^;]*HDAUDIO\\' -or
  $source -match '(?im)^[^;]*AddInterface\s*='){
  throw 'ROOT AddComponent INF must never match Realtek or audio KS interfaces'
 }
}
function Check-OwnedInf([string]$published,[string]$hash){
 if($published -notmatch '^oem[0-9]+\.inf$'){throw 'Invalid owned driver name'}
 $path=Join-Path $env:WINDIR ('INF\'+$published)
 if(!(Test-Path -LiteralPath $path) -or
    (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ne $hash){
  throw 'Installed extension INF does not match transaction fingerprint'
 }
}
function Recover-Owned {
 $state=Read-State
 if(!$state){return [pscustomobject]@{Clean=$true;Status='NOTHING_TO_RECOVER'}}
 if($state.Action -ne 'SyntheticRootAddComponent' -or
  $state.ExtensionInfHash -ne (Get-FileHash -LiteralPath $extInf -Algorithm SHA256).Hash){
  throw 'Journal mismatch. Never remove unknown drivers.'
 }
 $matching=@(List-Extension)
 if($matching.Count -gt 1){throw 'Multiple extensions with same original INF; manual review'}
 if($matching.Count -eq 1){
  if($state.PublishedExtension -and $matching[0] -ne $state.PublishedExtension){
   throw 'Different extension published name than journal; manual review'
  }
  Check-OwnedInf $matching[0] $state.ExtensionInfHash
  $output=@(& $pnp /delete-driver $matching[0] /uninstall 2>&1|ForEach-Object{"$_"})
  Log 'DELETE_EXTENSION' ("exit="+$LASTEXITCODE+" "+($output -join ' | '))
  if($LASTEXITCODE -ne 0){throw 'Owned root-only extension could not be safely removed'}
 }
 if(@(List-Extension).Count){throw 'Root-only extension INF still in Driver Store'}
 $children=@(Get-Children)
 if($children.Count){
  foreach($child in $children){
   # Don't touch any child unless its parent is the known owned synthetic root,
   # or the original owned ROOT devnode has already been safely removed.
   $rootState=Root-Status
   $parentRecorded=if($rootState.Journal){$rootState.Journal.DevNode}else{$null}
   if(!$parentRecorded -or $child.Parent -ine $parentRecorded){
    throw ('Unexpected APO child parent. Manual inspection: '+$child.InstanceId+' parent='+$child.Parent)
   }
   $remove=@(& $pnp /remove-device $child.InstanceId 2>&1|ForEach-Object{"$_"})
   Log 'REMOVE_CHILD' ('exit='+$LASTEXITCODE+' '+($remove -join ' | '))
   if($LASTEXITCODE -ne 0){throw 'Owned synthetic child removal failed'}
  }
 }
 if(@(Get-Children).Count){throw 'Synthetic APO child still present'}
 $rootStatus=Root-Status
 if($rootStatus.Journal){ & $rootScript -Action Rollback -AsJson -Confirm:$false |Out-Null }
 $componentStatus=Component-Status
 if($componentStatus.State){
  & $componentScript -Action Rollback -AsJson -Confirm:$false|Out-Null
 }
 $rootEnd=Root-Status
 $componentEnd=Component-Status
 if($rootEnd.Journal -or @($rootEnd.DevNodes).Count -ne 0 -or
  @($rootEnd.PublishedInfPackages).Count -ne 0 -or
  $componentEnd.State -or @($componentEnd.ExistingComponentInfPackages).Count -ne 0){
  throw 'ROOT/Component rollback not complete'
 }
 $a=Assert-Audio
 $state.Status='ROLLED_BACK'
 $state|Add-Member -NotePropertyName RolledBack -NotePropertyValue (Get-Date).ToString('o') -Force
 New-Item -ItemType Directory -Force -Path $folder|Out-Null
 [IO.File]::WriteAllText((Join-Path $folder 'completed.json'),($state|ConvertTo-Json -Depth 8),[Text.UTF8Encoding]::new($false))
 Remove-Item -LiteralPath $journal -Force
 Log 'PASS' 'Synthetic ROOT-only AddComponent extension + child + component / root rollback'
 return [pscustomobject]@{
  Clean=$true
  Status='ROLLED_BACK'
  RealtekEfxPreserved=[bool]$a.Realtek.VendorEfxUnchanged
  ComOnlyOwnerPreserved=[bool]$a.ComOnlyOwnershipStateMatches
  AudiodgPids=@($a.AudiodgPids)
 }
}
Validate-Extension
$state=Read-State
$root=Root-Status
$component=Component-Status
$extension=@(List-Extension)
$existingChildren=@(Get-Children)
if($Action -eq 'Plan'){
 $report=[pscustomobject]@{
  Action='Plan'
  ExistingTransaction=$state
  OriginalRootReady=[bool]$root.CanInstall
  ComponentStoreReady=[bool]$component.MayStageFreshComponent
  ExtensionStoreClear=($extension.Count -eq 0)
  ExistingComponentChildren=$existingChildren
  CanTest=(!$state -and $root.CanInstall -and $component.MayStageFreshComponent -and
      $extension.Count -eq 0 -and $existingChildren.Count -eq 0)
  MayModifyRealtek=$false
 }
 if($AsJson){$report|ConvertTo-Json -Depth 7}else{$report|Format-List}
 return
}
if($Action -eq 'Recover'){
 if(!$PSCmdlet.ShouldProcess($base,'Remove only journal-owned synthetic parent/child/INF packages')){return}
 $out=Recover-Owned
 if($AsJson){$out|ConvertTo-Json -Depth 7}else{$out|Format-List}
 return
}
if($Action -eq 'Run'){
 if($state -or !$root.CanInstall -or !$component.MayStageFreshComponent -or
    $extension.Count -gt 0 -or $existingChildren.Count -gt 0){
  throw 'Lab prerequisites not clear, inspect journals first'
 }
 $before=Assert-Audio
 if(!$PSCmdlet.ShouldProcess($base,'Stage owned component, attach ROOT-only extension, inspect child, roll back all')){return}
 $journalState=[pscustomobject][ordered]@{
  Action='SyntheticRootAddComponent'
  Started=(Get-Date).ToString('o')
  Status='STARTED'
  HardwareId=$base
  ExtensionInf=$extInf
  ExtensionInfHash=(Get-FileHash -LiteralPath $extInf -Algorithm SHA256).Hash
  PublishedExtension=$null
  RootDevnode=$null
  ComponentChildObserved=$false
  ObservedChild=$null
  OriginalAudiodgPids=@($before.AudiodgPids)
  OriginalVendorEfx=@($before.Realtek.EndpointCompositeEfx)
 }
 # Fix JSON null property explicitly: no undefined PowerShell 'null' token.
 $journalState.ObservedChild=$null
 Save-State $journalState
 Log 'START' ('ROOT-only AddComponent lab '+$journalState.ExtensionInfHash)
 $failure=$null
 $childSeen=$false
 try{
  $c=(& $componentScript -Action Stage -AsJson -Confirm:$false)|ConvertFrom-Json
  if($c.Status -ne 'STAGED_UNBOUND'){throw 'Isolated component staging not confirmed'}
  $r=(& $rootScript -Action Install -AsJson -Confirm:$false)|ConvertFrom-Json
  if($r.Status -ne 'PNP_LAB_INSTALLED'){throw 'ROOT parent installation failed'}
  $journalState.RootDevnode=$r.Device
  Save-State $journalState
  $out=@(& $pnp /add-driver $extInf /install 2>&1|ForEach-Object{"$_"})
  Log 'INSTALL_EXTENSION' ('exit='+$LASTEXITCODE+' '+($out -join ' | '))
  if($LASTEXITCODE -ne 0){throw 'Synthetic parent AddComponent extension install failed'}
  $found=@(List-Extension)
  if($found.Count -ne 1){throw 'Could not uniquely identify installed lab extension'}
  Check-OwnedInf $found[0] $journalState.ExtensionInfHash
  $journalState.PublishedExtension=$found[0]
  Save-State $journalState
  $devices=@(Get-Children)
  $rootPnp=(Root-Status)
  $rootDev=if($rootPnp.Journal){$rootPnp.Journal.DevNode}else{$null}
  $componentInf=(Component-Status)
  $expectedDriver=if($componentInf.State){$componentInf.State.PublishedInf}else{$null}
  $childSeen=($devices.Count -eq 1 -and $devices[0].Parent -ieq $rootDev -and
    $devices[0].PnpClass -eq 'AudioProcessingObject' -and
    $expectedDriver -and $devices[0].PublishedInf -ieq $expectedDriver)
  $journalState.ComponentChildObserved=[bool]$childSeen
  $journalState.ObservedChild=$devices
  $journalState.Status=if($childSeen){'CHILD_REGISTERED'}else{'CHILD_NOT_MATCHED'}
  Save-State $journalState
  $inspection=[pscustomobject]@{
    ChildObserved=[bool]$childSeen
    RootDevnode=$rootDev
    ExpectedChildDriver=$expectedDriver
    ChildPnPObjects=$devices
    ExtensionPublishedName=$found[0]
    RealtekUnmodified=(Assert-Audio).Realtek.VendorEfxUnchanged
    LiveRealtekAudioProcessingProven=$false
  }
  New-Item -ItemType Directory -Force -Path $folder|Out-Null
  [IO.File]::WriteAllText((Join-Path $folder 'bound-observation.json'),($inspection|ConvertTo-Json -Depth 7),[Text.UTF8Encoding]::new($false))
  if(!$childSeen){throw 'Windows did not produce the expected isolated APO child and parent relation; inspect evidence'}
 }catch{$failure=$_.Exception.Message;Log 'FAIL' $failure}
 finally{
  try{$cleanup=Recover-Owned}
  catch{
   $failure=(@($failure,$_.Exception.Message)|Where-Object{$_}) -join ' | ROLLBACK: '
   Log 'ROLLBACK_FAILURE' $_.Exception.Message
   $cleanup=[pscustomobject]@{Clean=$false;Status='MANUAL_REVIEW_REQUIRED'}
  }
 }
 $report=[pscustomobject][ordered]@{
   SyntheticRootOnlyAddComponentObserved=[bool]$childSeen
   SafeOwnedRollbackCompleted=[bool]$cleanup.Clean
   FinalStatus=$cleanup.Status
   OriginalRealtekEfxPreserved=[bool]$cleanup.RealtekEfxPreserved
   OriginalComOnlyOwnerPreserved=[bool]$cleanup.ComOnlyOwnerPreserved
   RealtekLiveAudioProcessingProven=$false
   Error=$failure
 }
 [IO.File]::WriteAllText((Join-Path $folder 'test-result.json'),($report|ConvertTo-Json -Depth 7),[Text.UTF8Encoding]::new($false))
 if($AsJson){$report|ConvertTo-Json -Depth 7}else{$report|Format-List}
 if(!$childSeen -or !$cleanup.Clean -or $failure){throw 'ROOT-only AddComponent test failed/inconclusive; inspect offline lab report'}
}
