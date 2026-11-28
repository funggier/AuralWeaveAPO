#Requires -Version 5.1
<#
.SYNOPSIS
  Test REAL PnP Extension INF bind/unbind on a non-audio synthetic ROOT devnode.
.DESCRIPTION
  Installs a unique ROOT AudioProcessingObject test devnode, installs a signed
  ROOT-only extension INF using pnputil /add-driver /install, checks association,
  then uninstalls only the owned extension with /delete-driver /uninstall and
  removes the original synthetic devnode. The physical Realtek device does NOT
  match the lab extension. No Realtek driver/FX, audio service, COM-only or
  Protected Audio settings are modified. A persistent journal enables Recover
  if interrupted. /force is NEVER used.
#>
[CmdletBinding(SupportsShouldProcess=$true,ConfirmImpact='High')]
param([ValidateSet('Plan','Run','Recover')][string]$Action='Plan',
      [switch]$AsJson)
$ErrorActionPreference='Stop'
$repo=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$rootInf=Join-Path $repo 'build\driver\test-signed-win10-isolated\RootExtensionLab\AuralWeaveAPORootExtensionLab.inf'
$rootCat=Join-Path (Split-Path -Parent $rootInf) 'AuralWeaveAPORootExtensionLab.cat'
$publishedOriginalName='AuralWeaveAPORootExtensionLab.inf'
$rootHw='ROOT\AURALWEAVEAPO_PNP_LAB_20261128'
$store=Join-Path $env:ProgramData 'AuralWeaveAPO'
$journal=Join-Path $store 'root-extension-uninstall-lab.json'
$pnp=Join-Path $env:WINDIR 'System32\pnputil.exe'
$folder=Join-Path $repo 'build\driver\root-extension-uninstall-lab'
$log=Join-Path $folder 'transaction.log'
$rootScript=Join-Path $PSScriptRoot 'pnp-isolated-apo-lab.ps1'
function Log([string]$phase,[string]$message){
 New-Item -ItemType Directory -Path $folder -Force|Out-Null
 [IO.File]::AppendAllText($log,('['+(Get-Date).ToString('o')+'] '+$phase+' '+$message+[Environment]::NewLine),
   [Text.UTF8Encoding]::new($false))
}
function Inventory {
 $raw=@(& $pnp /enum-drivers 2>&1|ForEach-Object{"$_"})
 if($LASTEXITCODE -ne 0){throw 'Cannot enumerate driver store'}
 $re=[regex]'(?im)^\s*Published Name:\s*(oem[0-9]+\.inf)\s*\r?\n\s*Original Name:\s*AuralWeaveAPORootExtensionLab\.inf\s*$'
 return @($re.Matches(($raw -join [Environment]::NewLine))|ForEach-Object{$_.Groups[1].Value.ToLowerInvariant()}|Select-Object -Unique)
}
function Read-State{
 if(!(Test-Path -LiteralPath $journal)){return $null}
 return (Get-Content -LiteralPath $journal -Raw -Encoding UTF8 | ConvertFrom-Json)
}
function Save-State($state) {
 New-Item -ItemType Directory -Path $store -Force|Out-Null
 $tmp=$journal+'.tmp'
 [IO.File]::WriteAllText($tmp,($state|ConvertTo-Json -Depth 9),[Text.UTF8Encoding]::new($false))
 Move-Item -LiteralPath $tmp -Destination $journal -Force
}
function SignedPkg {
 if(!(Test-Path -LiteralPath $rootInf) -or !(Test-Path -LiteralPath $rootCat)){
  throw 'Root-only INF/CAT missing. Run build-root-extension-lab.ps1'
 }
 if((Get-AuthenticodeSignature -LiteralPath $rootCat).Status -ne 'Valid'){
  throw 'Root-only extension CAT signature not valid'
 }
 $infText=Get-Content -LiteralPath $rootInf -Raw -Encoding UTF8
 if(!$infText.Contains($rootHw) -or $infText -match '(?im)^[^;]*HDAUDIO\\' -or
  $infText -match '(?im)^[^;]*SWC\\' -or
  !$infText.Contains('Class       = Extension')){
  throw 'Extension INF not restricted to unique synthetic root test HWID'
 }
}
function RootStatus {
 return ((& $rootScript -Action Status -AsJson)|ConvertFrom-Json)
}
function AudioStatus {
 $a=(& (Join-Path $PSScriptRoot 'audit-win10-apo-deployment.ps1') -AsJson)|ConvertFrom-Json
 $e=(& (Join-Path $PSScriptRoot 'check-audio-engine.ps1') -AsJson)|ConvertFrom-Json
 if(!$a.Realtek.VendorEfxUnchanged -or !$a.ComOnlyOwnershipStateMatches -or
  $e.ProtectedAudioDGTestBypass -ne 'NOT_SET'){
  throw 'Original audio health gate failed'
 }
 return $a
}
function Verify-Published($pkg,$expectedHash) {
 if($pkg -notmatch '^oem[0-9]+\.inf$'){throw 'Invalid owned published name'}
 $inst=Join-Path $env:WINDIR ('INF\'+$pkg)
 if(!(Test-Path -LiteralPath $inst) -or (Get-FileHash -LiteralPath $inst -Algorithm SHA256).Hash -ne $expectedHash){
  throw 'Owned published INF fingerprint differs'
 }
}
function RootExtBound($deviceId,$published) {
 if(!$deviceId -or !$published){return $false}
 $r=@(& $pnp /enum-devices /instanceid $deviceId /drivers 2>&1|ForEach-Object{"$_"})
 if($LASTEXITCODE -ne 0){return $false}
 $s=$r -join [Environment]::NewLine
 # Check actual extension package is listed as installed, not merely a matching driver.
 $head=($s -split '(?im)^\s*Matching Drivers:')[0]
 return ($head -match [regex]::Escape($published))
}
function Do-Recover([bool]$shouldProcess) {
 $state=Read-State
 if(!$state){return [pscustomobject]@{Status='NO_PENDING_LAB';Success=$true}}
 if($state.Action -ne 'TestRootExtensionInstall' -or
    $state.HardwareId -ne $rootHw){throw 'Journal is not a known owned synthetic extension trial'}
 $hash=(Get-FileHash -LiteralPath $rootInf -Algorithm SHA256).Hash
 if($state.SourceInfSha256 -ne $hash){throw 'Signed source INF fingerprint changed; refuse to guess cleanup'}
 $list=@(Inventory)
 if($list.Count -gt 1){throw 'Multiple matching extension packages; refuse auto-remove'}
 $pkg=if($state.PublishedInf){$state.PublishedInf}elseif($list.Count -eq 1){$list[0]}else{$null}
 if($pkg -and $list.Count -eq 1) {
  if($pkg -ne $list[0]){throw 'Recorded INF differs from inventory'}
  Verify-Published $pkg $hash
  if(!$shouldProcess){return [pscustomobject]@{Status='ROLLBACK_PLAN';PublishedInf=$pkg;Success=$false}}
  $output=@(& $pnp /delete-driver $pkg /uninstall 2>&1|ForEach-Object{"$_"})
  $code=$LASTEXITCODE
  Log 'REMOVE_EXTENSION' ('exit='+$code+' '+($output -join ' | '))
  if($code -ne 0){throw 'Safe PnP extension uninstall failed; no /force attempted'}
 }
 if(@(Inventory).Count){throw 'Synthetic extension INF remains after safe uninstall'}
 $rootState=RootStatus
 if($rootState.Journal) {
  if(!$shouldProcess){return [pscustomobject]@{Status='ROOT_ROLLBACK_PLAN';Success=$false}}
  & $rootScript -Action Rollback -AsJson -Confirm:$false | Out-Null
 }
 $rootEnd=RootStatus
 if(@($rootEnd.DevNodes).Count -ne 0 -or $rootEnd.Journal -or
  @(Inventory).Count -ne 0){throw 'Synthetic root / extension cleanup incomplete'}
 $a=AudioStatus
 if(@($a.AudiodgPids).Count -eq 0){throw 'No audiodg process after synthetic rollback'}
 $state.Status='ROLLED_BACK'
 $state|Add-Member -NotePropertyName RolledBack -NotePropertyValue (Get-Date).ToString('o') -Force
 New-Item -ItemType Directory -Path $folder -Force|Out-Null
 [IO.File]::WriteAllText((Join-Path $folder 'completed.json'),
  ($state|ConvertTo-Json -Depth 8),[Text.UTF8Encoding]::new($false))
 Remove-Item -LiteralPath $journal -Force
 Log 'PASS' 'Owned synthetic root extension package and devnode rolled back'
 return [pscustomobject]@{Status='ROLLED_BACK';Success=$true;RemovedExtension=$pkg;
   RealtekEFXPreserved=[bool]$a.Realtek.VendorEfxUnchanged;
   GlobalCOMOnlyOwnerPreserved=[bool]$a.ComOnlyOwnershipStateMatches;
   AudiodgPids=@($a.AudiodgPids)}
}
SignedPkg
$state=Read-State
$before=AudioStatus
$root=RootStatus
$inventory=@(Inventory)
if($Action -eq 'Plan'){
 $res=[pscustomobject]@{Action='Plan';Source=$rootInf;
   ExistingExtensionPackages=$inventory;Journal=$state;
   RootPnpLabCanInstall=[bool]$root.CanInstall;
   RealtekPhysicallyModified=$false;
   Ready=(!$state -and $root.CanInstall -and $inventory.Count -eq 0)}
 if($AsJson){$res|ConvertTo-Json -Depth 5}else{$res|Format-List}
 return
}
if($Action -eq 'Recover'){
 if(!$PSCmdlet.ShouldProcess($rootHw,'Uninstall exact owned ROOT-only Extension INF and ROOT-only PnP node')){return}
 $result=Do-Recover $true
 if($AsJson){$result|ConvertTo-Json -Depth 6}else{$result|Format-List}
 return
}
if($Action -eq 'Run'){
 if($state -or $inventory.Count -ne 0 -or !$root.CanInstall){
   throw 'A previous lab journal/driver/device exists; recover first'
 }
 if(!$PSCmdlet.ShouldProcess($rootHw,'Install and safely uninstall signed synthetic ROOT-only extension; never match Realtek')){return}
 $s=[pscustomobject][ordered]@{
   Action='TestRootExtensionInstall'
   HardwareId=$rootHw
   Started=(Get-Date).ToString('o')
   Status='STARTED'
   SourceInf=$rootInf
   SourceInfSha256=(Get-FileHash -LiteralPath $rootInf -Algorithm SHA256).Hash
   PublishedInf=$null
   RootDeviceId=$null
   ExtensionBoundToRoot=$false
   OEMBefore=@($before.Realtek.EndpointCompositeEfx)
   AudioDgPidsBefore=@($before.AudiodgPids)
 }
 Save-State $s
 Log 'BEGIN' ('ROOT-only extension trial '+$s.SourceInfSha256)
 $failed=$null
 $bound=$false
 $recorded=$null
 try {
  $r=(& $rootScript -Action Install -AsJson -Confirm:$false)|ConvertFrom-Json
  if($r.Status -ne 'PNP_LAB_INSTALLED'){throw 'Synthetic root installation not confirmed'}
  $s.RootDeviceId=$r.Device
  Save-State $s
  $out=@(& $pnp /add-driver $rootInf /install 2>&1|ForEach-Object{"$_"})
  $exit=$LASTEXITCODE
  Log 'ADD_EXTENSION' ('exit='+$exit+' '+($out -join ' | '))
  $new=@(Inventory)
  if($new.Count -eq 1){
    $s.PublishedInf=$new[0]
    Save-State $s
    Verify-Published $s.PublishedInf $s.SourceInfSha256
  }
  if($exit -ne 0 -or $new.Count -ne 1){throw 'pnputil /install did not add exactly one known ROOT-only extension'}
  $bound=RootExtBound $s.RootDeviceId $s.PublishedInf
  $s.ExtensionBoundToRoot=$bound
  $s.Status=if($bound){'BOUND_SYNTHETIC_ONLY'}else{'STAGED_NOT_BOUND'}
  Save-State $s
  $a=AudioStatus
  $recorded=[pscustomobject][ordered]@{
    SignedExtensionBoundToSyntheticRoot=$bound
    PublishedName=$s.PublishedInf
    RootDeviceId=$s.RootDeviceId
    RealtekOEMEFXPreserved=$a.Realtek.VendorEfxUnchanged
    OriginalCOMOnlyPreserved=$a.ComOnlyOwnershipStateMatches
    OriginalAudiodgStillRunning=(@($a.AudiodgPids).Count -gt 0)
    NoPhysicalAudioDriverWasTargeted=$true
  }
  [IO.File]::WriteAllText((Join-Path $folder 'bound-observation.json'),
     ($recorded|ConvertTo-Json -Depth 6),[Text.UTF8Encoding]::new($false))
  if(!$bound){throw 'PnP did not report extension bound to synthetic root; test inconclusive'}
 } catch {
  $failed=$_.Exception.Message
  Log 'ERROR' $failed
 } finally {
  try{$clean=Do-Recover $true}catch{
   $failed=(@($failed,$_.Exception.Message)|Where-Object{$_}) -join ' | ROLLBACK: '
   Log 'ROLLBACK_ERROR' $_.Exception.Message
   $clean=[pscustomobject]@{Success=$false;Status='MANUAL_REVIEW_REQUIRED'}
  }
 }
 $result=[pscustomobject][ordered]@{
  ExtensionWasBoundToSyntheticRoot=[bool]$bound
  SafeExtensionUninstallAndRootRollback=[bool]$clean.Success
  PostRollbackStatus=$clean.Status
  RealtekUntouched=[bool]($clean.RealtekEFXPreserved -and $clean.GlobalCOMOnlyOwnerPreserved)
  AudioDgPidsAfter=$clean.AudiodgPids
  PhysicalRealtekExtensionRollbackProven=$false
  Error=$failed
 }
 [IO.File]::WriteAllText((Join-Path $folder 'test-result.json'),
  ($result|ConvertTo-Json -Depth 7),[Text.UTF8Encoding]::new($false))
 if($AsJson){$result|ConvertTo-Json -Depth 7}else{$result|Format-List}
 if(!$bound -or !$clean.Success -or $failed){throw 'ROOT-only extension PnP lab did not fully pass; inspect local evidence'}
}
