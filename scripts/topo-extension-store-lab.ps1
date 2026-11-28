#Requires -Version 5.1
<#
.SYNOPSIS
  Controlled Driver Store staging of signed Win10 Realtek topology SFX extension candidate.
.DESCRIPTION
  Stage: pnputil /add-driver (NO /install), with owned published oem*.inf.
  Rollback: pnputil /delete-driver ONLY the proven newly-staged package.
  Does NOT use /install, /uninstall, /force, /reboot; never touches an OEM
  Realtek package, COM registration, FxProperties, audiodg, or audio services.
  Realtek topology SFX candidate is ONLY staged (not installed or bound).
  Existing OEM Realtek and A-Volute extensions are never modified or removed.
#>
[CmdletBinding(SupportsShouldProcess=$true,ConfirmImpact='High')]
param(
  [ValidateSet('Plan','Status','Stage','Rollback')][string]$Action='Plan',
  [switch]$AsJson
)
$ErrorActionPreference='Stop'
$repo=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$inf=Join-Path $repo 'build\driver\test-signed-win10-isolated\RealtekTopoSfxCandidate\AuralWeaveAPORealtekTopoSfxCandidate.inf'
$stateRoot=Join-Path $env:ProgramData 'AuralWeaveAPO'
$stateFile=Join-Path $stateRoot 'topo-extension-store-lab.json'
$logRoot=Join-Path $repo 'build\driver\topo-extension-stage-lab'
$pnp=Join-Path $env:windir 'System32\pnputil.exe'
$topoAudit=(& (Join-Path $PSScriptRoot 'audit-realtek-topology-sfx.ps1') -AsJson)|ConvertFrom-Json
if(!$topoAudit.SafeToBuildOfflineCandidate){throw 'Realtek OEM topology changed; refuse all store experiments'}
$infSource=Join-Path $repo 'drivers\win10\AuralWeaveAPORealtekTopoSfxCandidate.inf'
$cat=Join-Path (Split-Path -Parent $inf) 'AuralWeaveAPORealtekTopoSfxCandidate.cat'
if(!(Test-Path -LiteralPath $inf) -or !(Test-Path -LiteralPath $cat) -or
   (Get-AuthenticodeSignature -LiteralPath $cat).Status -ne 'Valid' -or
   (Get-FileHash -LiteralPath $inf -Algorithm SHA256).Hash -ne
     (Get-FileHash -LiteralPath $infSource -Algorithm SHA256).Hash){
  throw 'Topology SFX signed package is incomplete, untrusted or stale'
}
function Get-Inventory {
  $lines=@(& $pnp /enum-drivers 2>&1 | ForEach-Object{"$_"})
  if($LASTEXITCODE -ne 0){throw 'pnputil /enum-drivers failed'}
  $full=$lines -join [Environment]::NewLine
  $re=[regex]'(?im)^\s*Published Name:\s*(oem[0-9]+\.inf)\s*\r?\n\s*Original Name:\s*AuralWeaveAPORealtekTopoSfxCandidate\.inf\s*$'
  $found=@()
  foreach($m in $re.Matches($full)){$found+=($m.Groups[1].Value.ToLowerInvariant())}
  return @($found|Select-Object -Unique)
}
function Get-Audit {
  $json=(& (Join-Path $PSScriptRoot 'audit-win10-apo-deployment.ps1') -AsJson) -join [Environment]::NewLine
  return ($json | ConvertFrom-Json)
}
function Save-State($state) {
  New-Item -ItemType Directory -Path $stateRoot -Force | Out-Null
  $tmp=$stateFile+'.tmp'
  [IO.File]::WriteAllText($tmp,($state|ConvertTo-Json -Depth 10),[Text.UTF8Encoding]::new($false))
  Move-Item -LiteralPath $tmp -Destination $stateFile -Force
}
function Read-State {
  if(!(Test-Path -LiteralPath $stateFile)){return $null}
  return (Get-Content -LiteralPath $stateFile -Raw -Encoding UTF8 | ConvertFrom-Json)
}
function Log([string]$label,[string]$value) {
  New-Item -ItemType Directory -Path $logRoot -Force | Out-Null
  $log=Join-Path $logRoot 'driver-store-lab.log'
  [IO.File]::AppendAllText($log,("["+(Get-Date).ToString('o')+"] "+$label+" "+$value+[Environment]::NewLine),[Text.UTF8Encoding]::new($false))
}
function Assert-Fingerprint([string]$published,[string]$sourceHash) {
  if($published -notmatch '^oem[0-9]+\.inf$'){throw 'Published Name not a single oemN.inf'}
  $installed=Join-Path $env:windir ('INF\'+$published)
  if(!(Test-Path -LiteralPath $installed)){throw 'Published INF is missing: '+$installed}
  $hash=(Get-FileHash -LiteralPath $installed -Algorithm SHA256).Hash
  if($hash -ne $sourceHash){throw 'Published INF hash mismatch; refuse to remove another package'}
}
function Assert-NoAssociatedComponent {
  $devices=@(Get-PnpDevice -ErrorAction SilentlyContinue|
    Where-Object{$_.InstanceId -like '*VEN_AURA&CID_AWAPO*'})
  if($devices.Count){throw 'Component is bound to a PnP device; store-only rollback forbidden'}
}
$state=Read-State
$inventory=@(Get-Inventory)
if($Action -eq 'Plan' -or $Action -eq 'Status') {
  $audit=Get-Audit
  $report=[pscustomobject][ordered]@{
    Action=$Action
    ExistingComponentInfPackages=$inventory
    State=$state
    DriverStoreOnly=$true
    NoRealtekDeviceBinding=$true
    MayStageFreshComponent=[bool]($audit.MayStageComponentPackageOnly -and
      !$state -and $inventory.Count -eq 0)
    MayBindRealtekDriver=[bool]$audit.MayBindRealtekDriver
    VendorEfxPreserved=[bool]$audit.Realtek.VendorEfxUnchanged
    Note='Plan/Status is read-only. Stage adds the Topology SFX extension INF to Driver Store only; Rollback removes only the owned unbound test package.'
  }
  if($AsJson){$report|ConvertTo-Json -Depth 8}else{$report|Format-List}
  return
}
if($Action -eq 'Stage') {
  if($state){throw 'A driver-store transaction record exists; inspect -Action Status first'}
  if($inventory.Count){throw 'AuralWeave component INF already present. Refuse to claim ownership.'}
  $audit=Get-Audit
  if(!$audit.MayStageComponentPackageOnly){throw 'Realtek/signing/ownership gate failed; no staging attempted'}
  Assert-NoAssociatedComponent
  if(!$PSCmdlet.ShouldProcess($inf,'STAGE ONLY AuralWeaveAPO SoftwareComponent in driver store, NO /install')){return}
  $start=[pscustomobject][ordered]@{
    Started=(Get-Date).ToString('o')
    Action='StageRealtekTopoSfxStoreOnly'
    Status='STARTED'
    Repo=$repo
    SourceInf=$inf
    SourceInfSha256=(Get-FileHash -LiteralPath $inf -Algorithm SHA256).Hash
    PublishedInf=$null
    OriginalRealtekVendorEfx=@($audit.Realtek.EndpointCompositeEfx)
    OriginalAudioDgPids=@($audit.AudiodgPids)
    Note='DO NOT BIND Realtek SFX candidate; no active endpoint association made.'
  }
  Save-State $start
  Log 'BEGIN' ("component SHA256="+$start.SourceInfSha256)
  try {
    $output=@(& $pnp /add-driver $inf 2>&1 | ForEach-Object {"$_"})
    $exit=$LASTEXITCODE
    Log 'PNPUTIL_ADD' ("exit="+$exit+" output="+($output -join ' | '))
    $after=@(Get-Inventory)
    $new=@($after | Where-Object {$_ -notin $inventory})
    if($new.Count -eq 1){
      $start.PublishedInf=$new[0]
      Save-State $start
    }
    if($exit -ne 0 -or $new.Count -ne 1){
      throw ('pnputil stage exit '+$exit+'; new matching published packages='+$new.Count+
        '. State preserved for investigation; do not delete any unknown driver.')
    }
    Assert-Fingerprint $start.PublishedInf $start.SourceInfSha256
    Assert-NoAssociatedComponent
    $post=Get-Audit
    if(!$post.Realtek.VendorEfxUnchanged){throw 'Original Realtek EFX changed unexpectedly. Manual review required.'}
    $liveTopo=(& (Join-Path $PSScriptRoot 'audit-realtek-topology-sfx.ps1') -AsJson)|ConvertFrom-Json
    if(!$liveTopo.ExpectedOriginalVendorProperties){throw 'Unexpected topology SFX after store-only stage; investigate'}
    if(@($post.AudiodgPids).Count -eq 0){throw 'Audio engine no longer running; manual review required.'}
    $start.Status='STAGED_UNBOUND'
    Save-State $start
    Log 'PASS' ("staged "+$start.PublishedInf+"; Realtek vendor EFX preserved")
    $result=[pscustomobject]@{
      Action='Stage'
      PublishedInf=$start.PublishedInf
      Status=$start.Status
      RealtekVendorEfxPreserved=[bool]$post.Realtek.VendorEfxUnchanged
      PnpAudioComponentBound=$false
      AudiodgPids=@($post.AudiodgPids)
      AudioProcessingConfirmed=$false
      NextAction='Rollback'
    }
    if($AsJson){$result|ConvertTo-Json -Depth 5}else{$result|Format-List}
  } catch {
    $start.Status='REVIEW_REQUIRED'
    Save-State $start
    Log 'FAIL' $_.Exception.Message
    throw
  }
  return
}
if($Action -eq 'Rollback') {
  if(!$state){throw 'No recorded owned transaction to roll back'}
  if($state.Action -ne 'StageRealtekTopoSfxStoreOnly' -or $state.Status -notin @('STAGED_UNBOUND','REVIEW_REQUIRED')){
    throw 'Transaction status not eligible for automatic rollback'
  }
  if(!$state.PublishedInf){
    # Recover an interrupted Stage after pnputil reported the published name
    # but before the inventory parser recorded it.
    $log=Join-Path $logRoot 'driver-store-lab.log'
    if(!(Test-Path -LiteralPath $log)){throw 'Missing stage evidence; manual review required'}
    $lines=@(Get-Content -LiteralPath $log | Where-Object{
      $_ -match '\bPNPUTIL_ADD exit=0\b' -and
      $_ -match 'Driver package added successfully' -and
      $_ -match 'Published Name:\s+oem[0-9]+\.inf'
    })
    if($lines.Count -ne 1 -or $inventory.Count -ne 1){
      throw 'No unique pnputil success log and inventory; manual review required'
    }
    $fromLog=[regex]::Match($lines[0],'Published Name:\s+(oem[0-9]+\.inf)').Groups[1].Value
    if($fromLog -ine $inventory[0]){throw 'Driver inventory differs from recorded pnputil success'}
    Assert-Fingerprint $fromLog $state.SourceInfSha256
    $state | Add-Member -NotePropertyName PublishedInf -NotePropertyValue $fromLog -Force
    Save-State $state
    Log 'RECONCILE' ('owned staged package '+$fromLog+' based on matching hash/log')
  }
  $present=($state.PublishedInf -in $inventory)
  $alreadyDeleted=$false
  if(!$present) {
    # Crash recovery: pnputil succeeded but the last state write failed.
    # This path never deletes a second or unrelated package.
    $log=Join-Path $logRoot 'driver-store-lab.log'
    $safe=[regex]::Escape($state.PublishedInf)
    $recorded=if(Test-Path -LiteralPath $log){
      [bool](@(Get-Content -LiteralPath $log | Where-Object{
        $_ -match ('PNPUTIL_DELETE exit=0 package='+$safe+'\b') -and
        $_ -match 'Driver package deleted successfully'
      }).Count -gt 0)
    }else{$false}
    $publishedFile=Join-Path $env:windir ('INF\'+$state.PublishedInf)
    if(!$recorded -or (Test-Path -LiteralPath $publishedFile)){
      throw 'Package absent without a matching successful delete log; manual review required'
    }
    $alreadyDeleted=$true
    Log 'RECOVER' ('previous pnputil deletion confirmed for '+$state.PublishedInf)
  }else{
    Assert-Fingerprint $state.PublishedInf $state.SourceInfSha256
  }
  Assert-NoAssociatedComponent
  $audit=Get-Audit
  if(!$audit.Realtek.VendorEfxUnchanged){throw 'OEM EFX differs; abort store cleanup and investigate'}
  if(!$PSCmdlet.ShouldProcess($state.PublishedInf,'Finalize controlled unbound component-store rollback')){return}
  if(!$alreadyDeleted){
    $output=@(& $pnp /delete-driver $state.PublishedInf 2>&1|ForEach-Object{"$_"})
    $exit=$LASTEXITCODE
    Log 'PNPUTIL_DELETE' ("exit="+$exit+" package="+$state.PublishedInf+" output="+($output -join ' | '))
    if($exit -ne 0){throw 'pnputil store-only delete failed; state preserved'}
  }
  $after=@(Get-Inventory)
  if($state.PublishedInf -in $after){throw 'Owned INF still in driver store; state preserved'}
  $post=Get-Audit
  if(!$post.Realtek.VendorEfxUnchanged){throw 'Vendor EFX changed after rollback; investigate'}
  $state.Status='ROLLED_BACK'
  $state | Add-Member -NotePropertyName RolledBack -NotePropertyValue (Get-Date).ToString('o') -Force
  $record=Join-Path $logRoot 'completed-rollback.json'
  New-Item -ItemType Directory -Path $logRoot -Force|Out-Null
  [IO.File]::WriteAllText($record,($state|ConvertTo-Json -Depth 6),[Text.UTF8Encoding]::new($false))
  Remove-Item -LiteralPath $stateFile -Force
  Log 'PASS' ('rollback '+$state.PublishedInf+' Realtek EFX unchanged')
  $result=[pscustomobject]@{
    Action='Rollback'
    Status=$state.Status
    RemovedOnly=$state.PublishedInf
    RealtekVendorEfxPreserved=[bool]$post.Realtek.VendorEfxUnchanged
    AudiodgPids=@($post.AudiodgPids)
    AudioProcessingConfirmed=$false
    Evidence=$record
  }
  if($AsJson){$result|ConvertTo-Json -Depth 5}else{$result|Format-List}
}
