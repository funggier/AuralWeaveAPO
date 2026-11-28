#Requires -Version 5.1
<#
.SYNOPSIS
  Exercise reversible COM-only unregister/re-register without binding audio.
.DESCRIPTION
  Only for an existing known-owned COM-only registration. Saves the exact
  installed DLL and its management record; unregisters and immediately restores
  them. Refuses if the Windows audio engine has loaded the DLL, AuralWeave has
  a bound component, or a managed endpoint association exists. No pnputil,
  Realtek FX changes, audio service restart or protected audio bypass.
#>
[CmdletBinding(SupportsShouldProcess=$true,ConfirmImpact='High')]
param([ValidateSet('Plan','Rehearse')][string]$Action='Plan',[switch]$AsJson)
$ErrorActionPreference='Stop'
$repo=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$stateRoot=Join-Path $env:ProgramData 'AuralWeaveAPO'
$stateFile=Join-Path $stateRoot 'com-only.json'
$endpointFile=Join-Path $stateRoot 'endpoints.json'
$backupRoot=Join-Path $repo 'build\driver\local-com-lab'
$oldDll=Join-Path $env:ProgramFiles 'AuralWeaveAPO\AuralWeaveAPO.dll'
$manager=Join-Path $PSScriptRoot 'register-com-only.ps1'
$auditScript=Join-Path $PSScriptRoot 'audit-win10-apo-deployment.ps1'
function Audit {
  return ((& $auditScript -AsJson) -join [Environment]::NewLine|ConvertFrom-Json)
}
function ComStatus {
  return ((& $manager -Action Status -AsJson)-join [Environment]::NewLine|ConvertFrom-Json)
}
function BoundEndPoints {
  if(!(Test-Path -LiteralPath $endpointFile)){return 0}
  $data=Get-Content -LiteralPath $endpointFile -Raw -Encoding UTF8|ConvertFrom-Json
  return @($data).Count
}
function Assert-Preflight {
  $a=Audit
  $s=ComStatus
  if(!$a.Realtek.VendorEfxUnchanged){throw 'Realtek OEM EFX not matching baseline'}
  if(!$a.ComOnlyOwnershipStateMatches){throw 'No valid COM-only management ownership record'}
  if($a.ApoLoadedInAudioDg){throw 'Cannot unregister APO DLL loaded in audiodg'}
  if(@($a.AuralWeaveSoftwareComponentInstances).Count){throw 'APO SoftwareComponent is already bound'}
  if((BoundEndPoints) -ne 0){throw 'Managed APO endpoints exist; detach before COM handoff'}
  if($s.CaptureComPath -ine $oldDll -or $s.RenderComPath -ine $oldDll){
    throw 'COM registration does not match the owned DLL'
  }
  if(!(Test-Path -LiteralPath $oldDll) -or !(Test-Path -LiteralPath $stateFile)){
    throw 'Original DLL or ownership manifest missing'
  }
  return $a
}
$before=Assert-Preflight
if($Action -eq 'Plan') {
  $p=[pscustomobject]@{
    Action='Plan';ReadyToRehearse=$true
    KnownOwnedComPath=$oldDll
    KnownOwnedComHash=$before.ComOnlyInstalledDll.SHA256
    InfUsesSameClsids=$true
    LiveAudiodgApoLoaded=[bool]$before.ApoLoadedInAudioDg
    VendorEfxPreserved=[bool]$before.Realtek.VendorEfxUnchanged
    Note='Rehearse modifies ONLY owned COM-only registration and restores it. No driver bind or audio changes.'
  }
  if($AsJson){$p|ConvertTo-Json -Depth 5}else{$p|Format-List}
  return
}
if(!$PSCmdlet.ShouldProcess($oldDll,'Temporarily unregister known-owned COM-only APO and restore identical DLL/ownership record')){return}
New-Item -ItemType Directory -Path $backupRoot -Force | Out-Null
$backupDll=Join-Path $backupRoot 'original-com-only.dll'
$backupState=Join-Path $backupRoot 'original-com-only.json'
Copy-Item -LiteralPath $oldDll -Destination $backupDll -Force
Copy-Item -LiteralPath $stateFile -Destination $backupState -Force
$originalHash=(Get-FileHash -LiteralPath $oldDll -Algorithm SHA256).Hash
if((Get-FileHash -LiteralPath $backupDll -Algorithm SHA256).Hash -ne $originalHash){
  throw 'COM backup failed hash verification'
}
$previousStateHash=(Get-FileHash -LiteralPath $stateFile -Algorithm SHA256).Hash
$unregistered=$false
$restored=$false
$failure=$null
try {
  & $manager -Action Unregister -Confirm:$false | Out-Null
  $unregistered=$true
  $empty=ComStatus
  if($empty.CaptureComPath -or $empty.RenderComPath -or
     $empty.CaptureApoRegistered -or $empty.RenderApoRegistered){
    throw 'Original COM keys remain after owned unregister'
  }
  if(!(Audit).Realtek.VendorEfxUnchanged){throw 'OEM EFX changed during COM-only handoff'}
} catch {
  $failure=$_.Exception.Message
} finally {
  # Restore only if there are no foreign registrations; never overwrite other CLSIDs.
  try {
    $s=ComStatus
    if(!$s.CaptureComPath -and !$s.RenderComPath -and
       !$s.CaptureApoRegistered -and !$s.RenderApoRegistered) {
      & $manager -Action Register -DllPath $backupDll -Confirm:$false | Out-Null
    } elseif($s.CaptureComPath -ine $oldDll -or $s.RenderComPath -ine $oldDll) {
      throw 'Foreign or partial COM registration observed during restore'
    }
    $check=ComStatus
    if($check.CaptureComPath -ine $oldDll -or $check.RenderComPath -ine $oldDll){
      throw 'Restored COM paths are wrong'
    }
    if((Get-FileHash -LiteralPath $oldDll -Algorithm SHA256).Hash -ne $originalHash){
      throw 'Restored installed DLL differs from original backup'
    }
    # The Register command generated a fresh ownership record; restore exact
    # previous record only after proving its original DLL SHA still matches.
    Copy-Item -LiteralPath $backupState -Destination $stateFile -Force
    if((Get-FileHash -LiteralPath $stateFile -Algorithm SHA256).Hash -ne $previousStateHash){
      throw 'Ownership record was not faithfully restored'
    }
    $restored=$true
  } catch {
    $restored=$false
    $failure=(@($failure,$_.Exception.Message)|Where-Object{$_}) -join ' | RESTORE: '
  }
}
$after=Audit
$result=[pscustomobject][ordered]@{
  Action='Rehearse'
  UnregisteredAndVerified=$unregistered
  IdenticalComRegistrationRestored=$restored
  OriginalDllHash=$originalHash
  FinalDllHash=if(Test-Path -LiteralPath $oldDll){(Get-FileHash -LiteralPath $oldDll -Algorithm SHA256).Hash}else{$null}
  OriginalManagementRecordRestored=($restored -and
    (Get-FileHash -LiteralPath $stateFile -Algorithm SHA256).Hash -eq $previousStateHash)
  RealtekVendorEfxPreserved=[bool]$after.Realtek.VendorEfxUnchanged
  AudioDgPidsBefore=@($before.AudiodgPids)
  AudioDgPidsAfter=@($after.AudiodgPids)
  WindowsAudioEngineApoLoaded=[bool]$after.ApoLoadedInAudioDg
  RealtekDriverBoundByExperiment=$false
  Error=$failure
}
[IO.File]::WriteAllText((Join-Path $backupRoot 'com-rehearsal-result.json'),
  ($result|ConvertTo-Json -Depth 6),[Text.UTF8Encoding]::new($false))
if($AsJson){$result|ConvertTo-Json -Depth 6}else{$result|Format-List}
if(!$unregistered -or !$restored -or !$after.Realtek.VendorEfxUnchanged -or $failure){
  throw 'COM handoff rehearsal not fully successful; see local-com-lab evidence'
}
