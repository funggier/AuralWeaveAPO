#Requires -Version 5.1
<#
.SYNOPSIS
  Read-only negative-test regression: ROOT AddComponent did not create a child.
.DESCRIPTION
  This is NOT a pass for AddComponent. It only confirms failure was recorded,
  safe rollback completed and original Realtek endpoints/COM were preserved.
#>
[CmdletBinding()]
param([switch]$AsJson)
$ErrorActionPreference='Stop'
$repo=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$lab=Join-Path $repo 'build\driver\root-addcomponent-lab'
$inf=Join-Path $repo 'build\driver\test-signed-win10-isolated\RootChildLinkLab\AuralWeaveAPORootChildLinkLab.inf'
$cat=Join-Path (Split-Path $inf -Parent) 'AuralWeaveAPORootChildLinkLab.cat'
$source=Join-Path $repo 'drivers\win10\AuralWeaveAPORootChildLinkLab.inf'
$files=@('test-result.json','bound-observation.json','completed.json')
foreach($f in $files){
 if(!(Test-Path -LiteralPath (Join-Path $lab $f))){throw 'Missing negative-test evidence '+$f}
}
$failure=Get-Content (Join-Path $lab $files[0]) -Raw|ConvertFrom-Json
$observed=Get-Content (Join-Path $lab $files[1]) -Raw|ConvertFrom-Json
$completed=Get-Content (Join-Path $lab $files[2]) -Raw|ConvertFrom-Json
$journal=Join-Path $env:ProgramData 'AuralWeaveAPO\root-addcomponent-lab.json'
$root=(& (Join-Path $PSScriptRoot 'pnp-isolated-apo-lab.ps1') -Action Status -AsJson)|ConvertFrom-Json
$component=(& (Join-Path $PSScriptRoot 'isolated-apo-store-lab.ps1') -Action Status -AsJson)|ConvertFrom-Json
$audit=(& (Join-Path $PSScriptRoot 'audit-win10-apo-deployment.ps1') -AsJson)|ConvertFrom-Json
$engine=(& (Join-Path $PSScriptRoot 'check-audio-engine.ps1') -AsJson)|ConvertFrom-Json
$drivers=@(& (Join-Path $env:WINDIR 'System32\pnputil.exe') /enum-drivers 2>&1|ForEach-Object{"$_"})
if($LASTEXITCODE -ne 0){throw 'Driver inventory failed'}
$inventory=$drivers -join [Environment]::NewLine
$cases=[ordered]@{
 WdkSignedSourceIntact=((Get-AuthenticodeSignature -LiteralPath $cat).Status -eq 'Valid' -and
   (Get-FileHash -LiteralPath $inf -Algorithm SHA256).Hash -eq (Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash)
 ParentOnlyExtensionWasInstalled=($observed.RootDevnode -like 'ROOT\AUDIOPROCESSINGOBJECT\*' -and
   $observed.ExtensionPublishedName -match '^oem[0-9]+\.inf$')
 AddComponentChildWasNotObserved=(!$observed.ChildObserved -and @($observed.ChildPnPObjects).Count -eq 0)
 FailureFlagRecorded=(!$failure.SyntheticRootOnlyAddComponentObserved -and
   $failure.Error -match 'did not produce the expected isolated APO child')
 OwnedRollbackSuccess=($failure.SafeOwnedRollbackCompleted -and $failure.FinalStatus -eq 'ROLLED_BACK' -and
   $completed.Status -eq 'ROLLED_BACK')
 ExtensionUnstaged=($inventory -notmatch '(?im)^\s*Original Name:\s*AuralWeaveAPORootChildLinkLab\.inf\s*$')
 ComponentUnstaged=($component.State -eq $null -and @($component.ExistingComponentInfPackages).Count -eq 0)
 SyntheticParentAndDriverRemoved=(!$root.Journal -and @($root.DevNodes).Count -eq 0 -and
   @($root.PublishedInfPackages).Count -eq 0)
 NoInterruptedTransactionLeft=(!(Test-Path -LiteralPath $journal))
 OriginalRealtekEFXPreserved=($audit.Realtek.VendorEfxUnchanged -and $failure.OriginalRealtekEfxPreserved)
 GlobalCOMOnlyOwnershipPreserved=($audit.ComOnlyOwnershipStateMatches -and $failure.OriginalComOnlyOwnerPreserved)
 AudioEngineUnchanged=(@($audit.AudiodgPids).Count -gt 0 -and
   $engine.ProtectedAudioDGTestBypass -eq 'NOT_SET' -and !$audit.ApoLoadedInAudioDg)
}
$failed=@($cases.GetEnumerator()|Where-Object{-not $_.Value}|ForEach-Object{$_.Key})
$result=[pscustomobject][ordered]@{
 RollbackAndNegativeEvidencePassed=($failed.Count -eq 0)
 ChecksPassed=$cases.Count-$failed.Count
 ChecksTotal=$cases.Count
 Failures=$failed
 Checks=$cases
 PnPAddComponentChildCreationPassed=$false
 OriginalRealtekLineInProcessingConfirmed=$false
 ReadOnly=$true
}
if($AsJson){$result|ConvertTo-Json -Depth 7}else{$result|Format-List}
if($failed.Count){throw 'AddComponent rollback evidence/regression failed; manual review required'}
