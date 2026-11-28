#Requires -Version 5.1
<#
.SYNOPSIS
  Read-only regression after the synthetic APO-class PnP install/rollback lab.
.DESCRIPTION
  Checks saved evidence against the actual current Windows, including
  recorded device-relative HKR COM classes and signed Driver Store DLL.
  Does NOT install drivers, load audiodg or change registry.
#>
[CmdletBinding()]
param([switch]$AsJson)
$ErrorActionPreference='Stop'
$repo=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$lab=Join-Path $repo 'build\driver\isolated-pnp-lab'
$hkrFile=Join-Path $lab 'hkr-registration-evidence.json'
$endFile=Join-Path $lab 'completed-pnp-lab.json'
$buildFile=Join-Path $repo 'build\driver\test-signed-win10-isolated\PnpLab\pnp-lab-build-report.json'
foreach($f in @($hkrFile,$endFile,$buildFile)){
 if(!(Test-Path -LiteralPath $f)){throw "Missing local PnP test evidence: $f"}
}
$hkr=Get-Content -LiteralPath $hkrFile -Raw -Encoding UTF8|ConvertFrom-Json
$end=Get-Content -LiteralPath $endFile -Raw -Encoding UTF8|ConvertFrom-Json
$built=Get-Content -LiteralPath $buildFile -Raw -Encoding UTF8|ConvertFrom-Json
$status=(& (Join-Path $PSScriptRoot 'pnp-isolated-apo-lab.ps1') -Action Status -AsJson)|
 ConvertFrom-Json
$audio=(& (Join-Path $PSScriptRoot 'audit-win10-apo-deployment.ps1') -AsJson)|
 ConvertFrom-Json
$engine=(& (Join-Path $PSScriptRoot 'check-audio-engine.ps1') -AsJson)|
 ConvertFrom-Json
$expectedHw='ROOT\AURALWEAVEAPO_PNP_LAB_20261128'
$expectedHash=(Get-FileHash -LiteralPath (Join-Path $repo 'build\driver\test-signed-win10-isolated\PnpLab\AuralWeaveAPO.dll') -Algorithm SHA256).Hash
$found=@($hkr.CaptureAndRender)
$cases=[ordered]@{
 PnPLabPackageWasTestSigned=($built.CatalogSignature -eq 'Valid' -and
   $built.RealtekMatchImpossible -and $built.HardwareId -eq $expectedHw)
 PnPLabDeployedExpectedHwId=($hkr.SyntheticHardwareId -eq $expectedHw -and
   $hkr.InstanceId -like 'ROOT\AUDIOPROCESSINGOBJECT\*')
 PnPLabUsedOwnedPublishedInf=($hkr.PublishedDriver -match '^oem[0-9]+\.inf$')
 RealPnPDeviceHKRAndAudioEngineRegistered=($hkr.DeviceScopedCOMAndDllValid -and
   $found.Count -eq 2 -and @($found|Where-Object{-not $_.ClassRegistrationVerified}).Count -eq 0)
 NewIsolatedClsidsRecorded=('{ACE16894-1FF3-42B3-88C2-C06BCB64A44B}' -in @($found.CLSID) -and
   '{6A4F36AC-3383-408D-9CE4-53B6C350C8AF}' -in @($found.CLSID) -and
   '{E47AA197-5291-473D-985C-9221E4AA6381}' -notin @($found.CLSID))
 BothHKRClassesReferencedSignedDriverStoreDLL=(@($found|Where-Object {
   $_.Authenticode -eq 'Valid' -and $_.Sha256 -eq $expectedHash -and
   $_.InprocServerPath -like '*\DriverStore\FileRepository\*\AuralWeaveAPO.dll'
 }).Count -eq 2)
 OwnedSyntheticDevNodeRemoved=(@($status.DevNodes).Count -eq 0)
 OwnedSyntheticDriverStorePackageDeleted=(@($status.PublishedInfPackages).Count -eq 0)
 NoUnfinishedPnPTransaction=($null -eq $status.Journal -and $end.Status -eq 'ROLLED_BACK')
 OriginalRealtekAndCOMOwnerPreserved=($audio.Realtek.VendorEfxUnchanged -and
   $audio.ComOnlyOwnershipStateMatches)
 AudioDgStillAliveProtectedAudioUnchanged=(@($audio.AudiodgPids).Count -gt 0 -and
   $engine.ProtectedAudioDGTestBypass -eq 'NOT_SET')
 DoesNotClaimActualRealtekAudioProcessing=(!$audio.OriginalEndpointReady -and
   !$audio.ApoLoadedInAudioDg -and !$hkr.AudioEngineProcessingVerified)
}
$failed=@($cases.GetEnumerator()|Where-Object{-not $_.Value}|ForEach-Object{$_.Key})
$result=[pscustomobject]@{
 Passed=($failed.Count -eq 0)
 Total=$cases.Count
 Failures=$failed
 Checks=$cases
 ReadOnly=$true
 RealtekLiveAudioProcessingProven=$false
}
if($AsJson){$result|ConvertTo-Json -Depth 8}else{$result|Format-List}
if($failed.Count){throw ('PnP rollback regression failed: '+($failed -join ','))}
