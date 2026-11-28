#Requires -Version 5.1
<#
.SYNOPSIS
  Install/rollback a *synthetic ROOT* AudioProcessingObject PnP lab devnode.
.DESCRIPTION
  Distinct ROOT\AURALWEAVEAPO_PNP_LAB_20261128, never matches Realtek.
  Writes an ownership journal BEFORE touching PnP. No /reboot, no Realtek
  update, audio service restart, global COM registration or FX changes.
  Rollback removes ONLY the exact owned ROOT device and matching signed INF.
  A PnP success does not prove actual audiodg audio activation.
#>
[CmdletBinding(SupportsShouldProcess=$true,ConfirmImpact='High')]
param([ValidateSet('Plan','Status','Install','Rollback')][string]$Action='Plan',
      [switch]$AsJson)
$ErrorActionPreference='Stop'
$repo=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$hwid='ROOT\AURALWEAVEAPO_PNP_LAB_20261128'
$inf=Join-Path $repo 'build\driver\test-signed-win10-isolated\PnpLab\AuralWeaveAPOPnpLab.inf'
$cat=Join-Path (Split-Path -Parent $inf) 'AuralWeaveAPOPnpLab.cat'
$devcon='C:\Program Files (x86)\Windows Kits\10\Tools\10.0.28000.0\x64\devcon.exe'
$pnp=Join-Path $env:windir 'System32\pnputil.exe'
$root=Join-Path $env:ProgramData 'AuralWeaveAPO'
$journal=Join-Path $root 'isolated-pnp-lab.json'
$logRoot=Join-Path $repo 'build\driver\isolated-pnp-lab'
$log=Join-Path $logRoot 'pnp-lab.log'
function Log([string]$tag,[string]$data){
  New-Item -ItemType Directory -Path $logRoot -Force|Out-Null
  [IO.File]::AppendAllText($log,("["+(Get-Date).ToString('o')+"] "+$tag+
      " "+$data+[Environment]::NewLine),[Text.UTF8Encoding]::new($false))
}
function Read-State {
 if(!(Test-Path -LiteralPath $journal)){return $null}
 return Get-Content -LiteralPath $journal -Raw -Encoding UTF8 |ConvertFrom-Json
}
function Write-State($s){
 New-Item -ItemType Directory -Path $root -Force|Out-Null
 $tmp=$journal+'.tmp'
 [IO.File]::WriteAllText($tmp,($s|ConvertTo-Json -Depth 9),[Text.UTF8Encoding]::new($false))
 Move-Item -LiteralPath $tmp -Destination $journal -Force
}
function Devices{
  # DevCon creates ROOT\AUDIOPROCESSINGOBJECT\0000, not an InstanceId
  # beginning with the requested hardware ID. Compare hardware IDs on
  # members of the APO setup class, fail closed on any ambiguity.
  $found=@()
  foreach($device in @(Get-PnpDevice -Class AudioProcessingObject -ErrorAction SilentlyContinue)){
    if(!$device.InstanceId){continue}
    try{
      $ids=@((Get-PnpDeviceProperty -InstanceId $device.InstanceId -KeyName 'DEVPKEY_Device_HardwareIds' -ErrorAction Stop).Data)
      if($hwid -in $ids){$found+=$device}
    }catch{}
  }
  return @($found)
}
function Inventory{
 $lines=@(& $pnp /enum-drivers 2>&1|ForEach-Object{"$_"})
 if($LASTEXITCODE -ne 0){throw 'Cannot inspect Driver Store'}
 $r=[regex]'(?im)^\s*Published Name:\s*(oem[0-9]+\.inf)\s*\r?\n\s*Original Name:\s*AuralWeaveAPOPnpLab\.inf\s*$'
 return @($r.Matches(($lines -join [Environment]::NewLine)) |
  ForEach-Object {$_.Groups[1].Value.ToLowerInvariant()}| Select-Object -Unique)
}
function AudioSafety{
 $a=(& (Join-Path $PSScriptRoot 'audit-win10-apo-deployment.ps1') -AsJson)|
  ConvertFrom-Json
 $e=(& (Join-Path $PSScriptRoot 'check-audio-engine.ps1') -AsJson)|
  ConvertFrom-Json
 if(!$a.Realtek.VendorEfxUnchanged -or !$a.ComOnlyOwnershipStateMatches -or
    !$a.RunningKernelTestSigningActive -or
    $e.ProtectedAudioDGTestBypass -ne 'NOT_SET' -or
    $e.WindowsSystemEffectsDisabled -ne $false -or
    @($a.AudiodgPids).Count -eq 0){
  throw 'Realtek EFX / COM ownership / kernel or protected audio safety gate failed'
 }
 return $a
}
function Verify-Binary {
 foreach($p in @($inf,$cat,$devcon)){
  if(!(Test-Path -LiteralPath $p)){throw "Missing required file: $p"}
 }
 if((Get-AuthenticodeSignature -LiteralPath $cat).Status -ne 'Valid'){
  throw 'PnP lab catalog is not signed or trusted'
 }
 $src=Get-Content -LiteralPath $inf -Raw -Encoding UTF8
 if(!$src.Contains($hwid) -or $src.Contains('SWC\VEN_AURA&CID_AWAPO') -or
   $src.Contains('HDAUDIO\FUNC_01') -or
   !$src.Contains('Class       = AudioProcessingObject')){
   throw 'Lab INF is not restricted to the unique synthetic ROOT hardware ID'
 }
}
function Assert-OwnedPublished([string]$published,[string]$hash) {
 if($published -notmatch '^oem[0-9]+\.inf$'){throw 'Invalid published driver name'}
 $path=Join-Path $env:windir ('INF\'+$published)
 if(!(Test-Path -LiteralPath $path) -or
   (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ne $hash){
  throw 'Published INF differs from owned lab source; abort cleanup'
 }
}
Verify-Binary
$before=AudioSafety
$devices=@(Devices)
$inventory=@(Inventory)
$state=Read-State
if($Action -in @('Plan','Status')){
 $r=[pscustomobject]@{
  Action=$Action
  HardwareId=$hwid
  DevNodes=@($devices|ForEach-Object{$_.InstanceId})
  PublishedInfPackages=$inventory
  Journal=$state
  CanInstall=(!$state -and $inventory.Count -eq 0 -and $devices.Count -eq 0)
  NoPhysicalRealtekMatch=$true
  OriginalRealtekEfxPreserved=$true
  LiveAudiodgProcessingProven=$false
 }
 if($AsJson){$r|ConvertTo-Json -Depth 8}else{$r|Format-List}
 return
}
if($Action -eq 'Install'){
 if($state -or $inventory.Count -ne 0 -or $devices.Count -ne 0){
  throw 'Synthetic PnP lab state already exists, refuse new install'
 }
 if(!$PSCmdlet.ShouldProcess($hwid,'Create a unique synthetic ROOT APO-class devnode; never bind Realtek')){return}
 $s=[pscustomobject][ordered]@{
  Action='InstallSyntheticApoPnPLab'
  Status='STARTED'
  Started=(Get-Date).ToString('o')
  HardwareId=$hwid
  InfPath=$inf
  InfSHA256=(Get-FileHash -LiteralPath $inf -Algorithm SHA256).Hash
  PublishedInf=$null
  DevNode=$null
  OriginalComPath=$before.ComRegistration[0].Native64Path
  OriginalComDllSHA256=$before.ComOnlyInstalledDll.SHA256
  AudiodgPidsBefore=@($before.AudiodgPids)
 }
 Write-State $s
 Log 'BEGIN' ('install '+$hwid+' INF_SHA='+$s.InfSHA256)
 try {
  $out=@(& $devcon install $inf $hwid 2>&1|ForEach-Object{"$_"})
  $exit=$LASTEXITCODE
  Log 'DEVCON_INSTALL' ('exit='+$exit+' '+($out -join ' | '))
  $found=@(Inventory)
  $actual=@(Devices)
  if($found.Count -eq 1){
    $s.PublishedInf=$found[0]
    Write-State $s
    Assert-OwnedPublished $s.PublishedInf $s.InfSHA256
  }
  if($actual.Count -eq 1){
    $s.DevNode=$actual[0].InstanceId
    Write-State $s
  }
  if($exit -ne 0 -or $found.Count -ne 1 -or $actual.Count -ne 1){
    throw ('devcon install exit='+$exit+' publishedCount='+$found.Count+
           ' devCount='+$actual.Count+' output='+($out -join ' | '))
  }
  if($actual[0].PnpClass -ne 'AudioProcessingObject'){
    throw ('Synthetic devnode class mismatch: '+$actual[0].PnpClass)
  }
  $post=AudioSafety
  if($post.ComRegistration[0].Native64Path -ine $s.OriginalComPath -or
    $post.ComOnlyInstalledDll.SHA256 -ne $s.OriginalComDllSHA256){
   throw 'Global COM-only registration changed during synthetic lab'
  }
  $s.Status='PNP_LAB_INSTALLED'
  Write-State $s
  Log 'PASS' ('synthetic only '+$s.DevNode+' from '+$s.PublishedInf)
  $r=[pscustomobject]@{
    Status=$s.Status;Device=$s.DevNode;PublishedInf=$s.PublishedInf
    OriginalRealtekEfxPreserved=$true;ExistingComRegistrationPreserved=$true
    AudioEngineWasNotRestarted=(@($post.AudiodgPids) -join ',') -eq
       (@($before.AudiodgPids) -join ',')
    RealtekAudioProcessingProven=$false
    Next='Rollback'
  }
  if($AsJson){$r|ConvertTo-Json -Depth 4}else{$r|Format-List}
 }catch{
  $s.Status='REVIEW_REQUIRED'
  Write-State $s
  Log 'ERROR' $_.Exception.Message
  throw
 }
 return
}
if($Action -eq 'Rollback'){
 if(!$state -or $state.Action -ne 'InstallSyntheticApoPnPLab' -or
  $state.HardwareId -ine $hwid -or
  $state.InfSHA256 -ne (Get-FileHash -LiteralPath $inf -Algorithm SHA256).Hash){
  throw 'No matching PnP lab ownership record; refuse to remove a device'
 }
 if($state.Status -notin @('STARTED','PNP_LAB_INSTALLED','REVIEW_REQUIRED')){
  throw 'Ownership journal status not eligible for rollback'
 }
 if($devices.Count -gt 1 -or $inventory.Count -gt 1){
   throw 'Ambiguous multiple synthetic devices or INF packages; manual review needed'
 }
 if($devices.Count -eq 1) {
   if($state.DevNode -and $devices[0].InstanceId -ine $state.DevNode){
     throw 'Device instance differs from recorded owned device'
   }
   if(!$PSCmdlet.ShouldProcess($devices[0].InstanceId,'Remove only owned synthetic ROOT APO device')){return}
   $o=@(& $pnp /remove-device $devices[0].InstanceId 2>&1|ForEach-Object{"$_"})
   $exit=$LASTEXITCODE
   Log 'PNPUTIL_REMOVE_DEVICE' ('exit='+$exit+' '+($o -join ' | '))
   if($exit -ne 0){throw 'Owned synthetic PnP device removal failed; state preserved'}
 }
 $remaining=@(Devices)
 if($remaining.Count){throw 'Synthetic PnP device still exists after remove; state preserved'}
 $staged=@(Inventory)
 if($staged.Count -eq 1){
   if($state.PublishedInf -and $state.PublishedInf -ine $staged[0]){
     throw 'Staged INF differs from the original journal'
   }
   Assert-OwnedPublished $staged[0] $state.InfSHA256
   $o=@(& $pnp /delete-driver $staged[0] 2>&1|ForEach-Object{"$_"})
   $exit=$LASTEXITCODE
   Log 'PNPUTIL_DELETE_DRIVER' ('exit='+$exit+' '+($o -join ' | '))
   if($exit -ne 0){throw 'Owned synthetic INF not deleted; journal preserved'}
 }elseif($staged.Count -gt 1){throw 'Ambiguous lab INF ownership'}
 if(@(Inventory).Count -ne 0 -or @(Devices).Count -ne 0){
   throw 'Cleanup left synthetic PnP objects; journal preserved'
 }
 $after=AudioSafety
 if($after.ComRegistration[0].Native64Path -ine $state.OriginalComPath -or
    $after.ComOnlyInstalledDll.SHA256 -ne $state.OriginalComDllSHA256){
   throw 'Global COM-only registration changed; do not conclude rollback'
 }
 $state.Status='ROLLED_BACK'
 $state|Add-Member -NotePropertyName RolledBack -NotePropertyValue (Get-Date).ToString('o') -Force
 New-Item -ItemType Directory -Path $logRoot -Force|Out-Null
 $completed=Join-Path $logRoot 'completed-pnp-lab.json'
 [IO.File]::WriteAllText($completed,($state|ConvertTo-Json -Depth 8),[Text.UTF8Encoding]::new($false))
 Remove-Item -LiteralPath $journal -Force
 Log 'PASS' ('synthetic device/INF removed; Realtek and COM untouched')
 $r=[pscustomobject]@{
   Status='ROLLED_BACK';RemovedOnly=$hwid
   OriginalRealtekEfxPreserved=$true
   OriginalComRegistrationPreserved=$true
   OriginalAudiodgPids=@($after.AudiodgPids)
   RealtekAudioProcessingProven=$false
   Evidence=$completed
 }
 if($AsJson){$r|ConvertTo-Json -Depth 4}else{$r|Format-List}
}
