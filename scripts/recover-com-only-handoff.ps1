#Requires -Version 5.1
<#
.SYNOPSIS
  Recover owned AuralWeaveAPO COM-only registration after an interrupted lab.
.DESCRIPTION
  Fail closed. Only restore the exact previously backed-up DLL and manifest
  if both AuralWeave CLSIDs are absent, there is no active software component
  or audiodg APO, and original Realtek EFX is unchanged. Never overwrite an
  unknown COM owner or install a driver. Idempotent if already restored.
#>
[CmdletBinding(SupportsShouldProcess=$true,ConfirmImpact='High')]
param([switch]$AsJson)
$ErrorActionPreference='Stop'
$root=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$backup=Join-Path $root 'build\driver\local-com-lab'
$dllBackup=Join-Path $backup 'original-com-only.dll'
$recordBackup=Join-Path $backup 'original-com-only.json'
$dll=Join-Path $env:ProgramFiles 'AuralWeaveAPO\AuralWeaveAPO.dll'
$record=Join-Path $env:ProgramData 'AuralWeaveAPO\com-only.json'
$manager=Join-Path $PSScriptRoot 'register-com-only.ps1'
if(!(Test-Path -LiteralPath $dllBackup) -or !(Test-Path -LiteralPath $recordBackup)) {
  throw 'No previous COM-only backups exist; nothing to recover'
}
$old=Get-Content -LiteralPath $recordBackup -Raw -Encoding UTF8|ConvertFrom-Json
$hash=(Get-FileHash -LiteralPath $dllBackup -Algorithm SHA256).Hash
if($old.InstallType -ne 'COM_ONLY_NO_ENDPOINT' -or
   $old.InstalledPath -ine $dll -or $old.Sha256 -ne $hash){
  throw 'Backup ownership manifest does not match backup DLL or destination'
}
$pre=(& (Join-Path $PSScriptRoot 'audit-win10-apo-deployment.ps1') -AsJson)|ConvertFrom-Json
if(!$pre.Realtek.VendorEfxUnchanged -or $pre.ApoLoadedInAudioDg -or
  @($pre.AuralWeaveSoftwareComponentInstances).Count -gt 0) {
  throw 'OEM EFX or audio engine safety condition failed; no recovery attempted'
}
$s=(& $manager -Action Status -AsJson)|ConvertFrom-Json
if($s.CaptureComPath -or $s.RenderComPath -or $s.CaptureApoRegistered -or $s.RenderApoRegistered){
  if($pre.ComOnlyOwnershipStateMatches -and $pre.ComOnlyInstalledDll.SHA256 -eq $hash) {
    $result=[pscustomobject]@{Status='ALREADY_RESTORED';Hash=$hash;OEMPreserved=$true}
    if($AsJson){$result|ConvertTo-Json}else{$result|Format-List}
    return
  }
  throw 'A COM class already exists but does not match backup owner. Refuse overwrite.'
}
if(Test-Path -LiteralPath $dll -or Test-Path -LiteralPath $record) {
  throw 'Partial installation files exist; manual review needed'
}
if(!$PSCmdlet.ShouldProcess($dll,'Restore exactly backed-up COM-only DLL and ownership manifest')){return}
& $manager -Action Register -DllPath $dllBackup -Confirm:$false | Out-Null
if((Get-FileHash -LiteralPath $dll -Algorithm SHA256).Hash -ne $hash){
  throw 'Restored COM binary hash mismatch'
}
Copy-Item -LiteralPath $recordBackup -Destination $record -Force
$after=(& (Join-Path $PSScriptRoot 'audit-win10-apo-deployment.ps1') -AsJson)|ConvertFrom-Json
if(!$after.ComOnlyOwnershipStateMatches -or !$after.Realtek.VendorEfxUnchanged){
  throw 'Restore postconditions failed'
}
$result=[pscustomobject]@{Status='RECOVERED';Hash=$hash;OEMPreserved=$true}
if($AsJson){$result|ConvertTo-Json}else{$result|Format-List}
