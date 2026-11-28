#Requires -Version 5.1
<#
.SYNOPSIS
  Read-only regression of real PnP bind/unbind on synthetic ROOT-only extension.
.DESCRIPTION
  Validates signed extension package and its previous bind+safe rollback evidence
  against the CURRENT local Windows state. No driver, registry or audio changes.
#>
[CmdletBinding()]
param([switch]$AsJson)
$ErrorActionPreference='Stop'
$repo=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$folder=Join-Path $repo 'build\driver\root-extension-uninstall-lab'
$sourceInf=Join-Path $repo 'drivers\win10\AuralWeaveAPORootExtensionLab.inf'
$stagedInf=Join-Path $repo 'build\driver\test-signed-win10-isolated\RootExtensionLab\AuralWeaveAPORootExtensionLab.inf'
$catalog=Join-Path (Split-Path -Parent $stagedInf) 'AuralWeaveAPORootExtensionLab.cat'
$build=Join-Path (Split-Path -Parent $stagedInf) 'build-report.json'
$boundFile=Join-Path $folder 'bound-observation.json'
$completedFile=Join-Path $folder 'completed.json'
$endFile=Join-Path $folder 'test-result.json'
foreach($path in @($sourceInf,$stagedInf,$catalog,$build,$boundFile,$completedFile,$endFile)){
 if(!(Test-Path -LiteralPath $path)){throw "Missing local root-extension test evidence: $path"}
}
$built=Get-Content -LiteralPath $build -Raw -Encoding UTF8|ConvertFrom-Json
$observed=Get-Content -LiteralPath $boundFile -Raw -Encoding UTF8|ConvertFrom-Json
$finished=Get-Content -LiteralPath $completedFile -Raw -Encoding UTF8|ConvertFrom-Json
$result=Get-Content -LiteralPath $endFile -Raw -Encoding UTF8|ConvertFrom-Json
$pnp=Join-Path $env:WINDIR 'System32\pnputil.exe'
$inventory=@(& $pnp /enum-drivers 2>&1|ForEach-Object{"$_"})
if($LASTEXITCODE -ne 0){throw 'pnputil driver inventory failed'}
$joined=$inventory -join [Environment]::NewLine
$realtek=@(Get-PnpDevice -Class Media -ErrorAction SilentlyContinue|
 Where-Object{$_.InstanceId -like 'HDAUDIO\FUNC_01&VEN_10EC&DEV_0897&SUBSYS_18491897*' -and $_.Status -eq 'OK'})
$root=(& (Join-Path $PSScriptRoot 'pnp-isolated-apo-lab.ps1') -Action Status -AsJson)|ConvertFrom-Json
$audit=(& (Join-Path $PSScriptRoot 'audit-win10-apo-deployment.ps1') -AsJson)|ConvertFrom-Json
$engine=(& (Join-Path $PSScriptRoot 'check-audio-engine.ps1') -AsJson)|ConvertFrom-Json
$pending=Join-Path $env:ProgramData 'AuralWeaveAPO\root-extension-uninstall-lab.json'
$cases=[ordered]@{
  OfflineRootExtensionInfRestrictedToRoot=($built.RealtekHardwareMatchImpossible -and
    (Get-Content -LiteralPath $sourceInf -Raw).Contains('ROOT\AURALWEAVEAPO_PNP_LAB_20261128') -and
    !(Get-Content -LiteralPath $sourceInf -Raw).Contains('HDAUDIO\FUNC_01'))
  SignedSourceInfMatchesStaged=($built.InfSHA256 -eq (Get-FileHash -LiteralPath $sourceInf -Algorithm SHA256).Hash -and
    $built.InfSHA256 -eq (Get-FileHash -LiteralPath $stagedInf -Algorithm SHA256).Hash)
  CatalogLocallyTestSigned=((Get-AuthenticodeSignature -LiteralPath $catalog).Status -eq 'Valid')
  WdkVerificationThreeOfThree=(@($built.InfChecks|Where-Object ExitCode -ne 0).Count -eq 0 -and
    @($built.InfChecks).Count -eq 3)
  WindowsActuallyBoundRootOnlyExtension=([bool]$observed.SignedExtensionBoundToSyntheticRoot -and
    $observed.RootDeviceId -like 'ROOT\AUDIOPROCESSINGOBJECT\*' -and
    $observed.PublishedName -match '^oem[0-9]+\.inf$')
  WindowsUninstalledOwnedExtension=($finished.Status -eq 'ROLLED_BACK' -and
    $result.SafeExtensionUninstallAndRootRollback -and
    $result.ExtensionWasBoundToSyntheticRoot)
  SamePublishedInfTrackedFromBindToRollback=($observed.PublishedName -eq $finished.PublishedInf -and
    $finished.SourceInfSha256 -eq $built.InfSHA256)
  PublishedExtensionDriverAbsent=($joined -notmatch '(?im)^\s*Original Name:\s*AuralWeaveAPORootExtensionLab\.inf\s*$' -and
    !(Test-Path -LiteralPath (Join-Path $env:WINDIR ('INF\'+$finished.PublishedInf))))
  SyntheticRootDevnodeAbsent=(@($root.DevNodes).Count -eq 0)
  OriginalSyntheticRootLabRolledBack=($null -eq $root.Journal -and
    @($root.PublishedInfPackages).Count -eq 0)
  NoPendingRootExtensionTransaction=(!(Test-Path -LiteralPath $pending))
  OriginalRealtekMediaDriverStillRunning=($realtek.Count -eq 1)
  RealtekOEMEffectsAndCOMPreserved=($audit.Realtek.VendorEfxUnchanged -and
    $audit.ComOnlyOwnershipStateMatches)
  WindowsAudioDGAlive=(@($audit.AudiodgPids).Count -gt 0)
  ProtectedAudioTestBypassNotSet=($engine.ProtectedAudioDGTestBypass -eq 'NOT_SET')
  NoFalseOriginalAudioProcessingClaim=(!$audit.OriginalEndpointReady -and
    !$result.PhysicalRealtekExtensionRollbackProven -and
    !$audit.ApoLoadedInAudioDg)
}
$failed=@($cases.GetEnumerator()|Where-Object{-not $_.Value}|ForEach-Object{$_.Key})
$out=[pscustomobject][ordered]@{
  Passed=($failed.Count -eq 0)
  Total=$cases.Count
  PassedCount=$cases.Count-$failed.Count
  Failures=$failed
  Cases=$cases
  RealtekPhysicalExtensionRollbackProven=$false
  OriginalLineInAudioProcessed=$false
  ReadOnly=$true
}
if($AsJson){$out|ConvertTo-Json -Depth 7}else{$out|Format-List}
if($failed.Count){throw 'Synthetic ROOT extension rollback regression failed; review local results'}
