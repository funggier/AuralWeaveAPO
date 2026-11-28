#Requires -Version 5.1
<#
.SYNOPSIS
  Read-only regression checks for the current unbound Windows 10 test lab.
.DESCRIPTION
  Use after stage/rollback and COM handoff rehearsal. Asserts that OEM
  Realtek effects survive and no driver-store transaction remains open.
  This is NOT a DSP/live audio test.
#>
[CmdletBinding()]
param([switch]$AsJson)
$ErrorActionPreference='Stop'
$root=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$a=(& (Join-Path $PSScriptRoot 'audit-win10-apo-deployment.ps1') -AsJson)|ConvertFrom-Json
$p=(& (Join-Path $PSScriptRoot 'component-driver-store-lab.ps1') -Action Status -AsJson)|ConvertFrom-Json
$c=(& (Join-Path $PSScriptRoot 'register-com-only.ps1') -Action Status -AsJson)|ConvertFrom-Json
$cases=[ordered]@{
 Windows10Build19045=($a.OsBuild -eq '19045')
 KernelTestSigningActive=[bool]$a.RunningKernelTestSigningActive
 LocalTestSignatureValid=($a.SignedComponentDll.Authenticode -eq 'Valid' -and $a.SignedComponentCat.Authenticode -eq 'Valid')
 SignedPackageTracksSource=[bool]$a.SignedInfSourceHashesMatch
 VendorEndpointAndTopologyEfxPreserved=[bool]$a.Realtek.VendorEfxUnchanged
 OriginalWaveFxRemainsUnmodified=(-not $a.Realtek.WaveFx0Present)
 OwnedComRegistrationRestored=([bool]$a.ComOnlyOwnershipStateMatches -and
   $c.CaptureComPath -eq $a.ComOnlyInstalledDll.Path -and
   $c.RenderComPath -eq $a.ComOnlyInstalledDll.Path)
 OldComDllHashRecorded=($a.ComOnlyInstalledDll.SHA256 -eq $c.ManagementInstalledHash)
 NoSoftwareComponentBound=(@($a.AuralWeaveSoftwareComponentInstances).Count -eq 0)
 NoDriverStoreTransactionOpen=($null -eq $p.State)
 NoExperimentalComponentDriverStaged=(@($p.ExistingComponentInfPackages).Count -eq 0)
 AudiodgStillRunning=(@($a.AudiodgPids).Count -gt 0)
 NoUnverifiedAudioActivationClaim=(-not $a.OriginalEndpointReady -and
    -not $a.ApoLoadedInAudioDg -and -not $a.MayBindRealtekDriver)
}
$failed=@($cases.GetEnumerator()|Where-Object{-not $_.Value}|ForEach-Object{$_.Key})
$result=[pscustomobject]@{
   Passed=($failed.Count -eq 0)
   Total=$cases.Count
   Failures=$failed
   Checks=$cases
   ReadOnly=$true
   LiveAudioVerified=$false
}
if($AsJson){$result|ConvertTo-Json -Depth 7}else{$result|Format-List}
if($failed.Count){throw ('Deployment safety regressions: '+($failed -join ', '))}
