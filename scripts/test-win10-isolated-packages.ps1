#Requires -Version 5.1
<#
.SYNOPSIS
  Read-only signed APO class / Realtek topology SFX readiness regression.
.DESCRIPTION
  20+ checks across local WDK packages, PnP Driver Store cleanup, Realtek OEM,
  COM owner, Audio Engine and rollback backups. Does NOT perform a live bind.
#>
[CmdletBinding()]
param([switch]$AsJson)
$ErrorActionPreference='Stop'
$repo=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$stage=Join-Path $repo 'build\driver\test-signed-win10-isolated'
$component=Join-Path $stage 'Component'
$topoPackage=Join-Path $stage 'RealtekTopoSfxCandidate'
$cm=Join-Path $component 'AuralWeaveAPOComponentIsolated.inf'
$cmSrc=Join-Path $repo 'drivers\win10\AuralWeaveAPOComponentIsolated.inf'
$ex=Join-Path $topoPackage 'AuralWeaveAPORealtekTopoSfxCandidate.inf'
$exSrc=Join-Path $repo 'drivers\win10\AuralWeaveAPORealtekTopoSfxCandidate.inf'
$cmCat=Join-Path $component 'AuralWeaveAPOIsolated.cat'
$exCat=Join-Path $topoPackage 'AuralWeaveAPORealtekTopoSfxCandidate.cat'
$dll=Join-Path $component 'AuralWeaveAPO.dll'
$verifier='C:\Program Files (x86)\Windows Kits\10\Tools\10.0.28000.0\x64\InfVerif.exe'
$aud=(& (Join-Path $PSScriptRoot 'audit-win10-apo-deployment.ps1') -AsJson)|ConvertFrom-Json
$engine=(& (Join-Path $PSScriptRoot 'check-audio-engine.ps1') -AsJson)|ConvertFrom-Json
$ks=(& (Join-Path $PSScriptRoot 'audit-realtek-topology-sfx.ps1') -AsJson)|ConvertFrom-Json
$componentStore=(& (Join-Path $PSScriptRoot 'isolated-apo-store-lab.ps1') -Action Status -AsJson)|ConvertFrom-Json
$extensionStore=(& (Join-Path $PSScriptRoot 'topo-extension-store-lab.ps1') -Action Status -AsJson)|ConvertFrom-Json
$verifyResults=@()
foreach($inf in @($cm,$ex)) {
  foreach($mode in @('/w','/u','/h')){
    $o=@(& $verifier $mode $inf 2>&1|ForEach-Object{"$_"})
    $verifyResults += [pscustomobject]@{Inf=$inf;Mode=$mode;Pass=($LASTEXITCODE -eq 0);
      Errors=$o}
  }
}
$backupFolder=Join-Path $repo 'build\driver\realtek-activation-backup'
$backups=@(Get-ChildItem -LiteralPath $backupFolder -Directory -ErrorAction SilentlyContinue |
  Sort-Object Name -Descending)
$backup=$null
if($backups.Count){$file=Join-Path $backups[0].FullName 'manifest.json';
  if(Test-Path -LiteralPath $file){$backup=Get-Content $file -Raw -Encoding UTF8|ConvertFrom-Json}
}
function ValidManifest($m) {
  if(!$m){return $false}
  $needed=@('oem12.inf','oem26.inf','oem42.inf','oem43.inf')
  if(@($m.OriginalDriverPkgs).Count -ne 4){return $false}
  foreach($pkg in $needed){
    $entry=@($m.OriginalDriverPkgs|Where-Object PublishedName -eq $pkg)
    if($entry.Count -ne 1 -or @($entry[0].Files).Count -lt 1){return $false}
    foreach($f in $entry[0].Files){
      $path=Join-Path (Join-Path $backups[0].FullName ($pkg -replace '\.inf$','')) $f.RelativePath
      if(!(Test-Path -LiteralPath $path) -or
        (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ne $f.SHA256){
        return $false
      }
    }
  }
  foreach($f in @($m.OriginalRegistryExports)){
    if(!(Test-Path -LiteralPath $f.Path) -or
      (Get-FileHash -LiteralPath $f.Path -Algorithm SHA256).Hash -ne $f.SHA256){return $false}
  }
  return $true
}
$dev=@(Get-PnpDevice -Class Media -ErrorAction Stop|
 Where-Object{$_.InstanceId -like 'HDAUDIO\FUNC_01&VEN_10EC&DEV_0897&SUBSYS_18491897*'})
$pnpText=''
if($dev.Count -eq 1){
  $pnpText=(& (Join-Path $env:windir 'System32\pnputil.exe') /enum-devices /instanceid $dev[0].InstanceId /drivers) -join [Environment]::NewLine
}
$componentSource=if(Test-Path -LiteralPath $cmSrc){Get-Content -LiteralPath $cmSrc -Raw}else{''}
$extensionSource=if(Test-Path -LiteralPath $exSrc){Get-Content -LiteralPath $exSrc -Raw}else{''}
$nativeSource=Get-Content -LiteralPath (Join-Path $repo 'src\AuralWeave.APO\AuralWeaveAPO.cpp') -Raw
$smokeSource=Get-Content -LiteralPath (Join-Path $repo 'src\AuralWeave.APO\apo_smoke.cpp') -Raw
$runtime=(& (Join-Path $PSScriptRoot 'observe-apo-runtime.ps1') -AsJson)|ConvertFrom-Json
$probeSetting=(& (Join-Path $PSScriptRoot 'manage-apo-runtime-probe.ps1') -Action Status -AsJson)|ConvertFrom-Json
$case=[ordered]@{
  Windows10Build19045=($aud.OsBuild -eq '19045')
  KernelTestSigningActive=[bool]$aud.RunningKernelTestSigningActive
  NativeApoClassRegistered=(Test-Path -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{5989fce8-9cd0-467d-8a6a-5419e31529d4}')
  IsolatedApoInfClass=($componentSource -match 'Class\s*=\s*AudioProcessingObject' -and
    $componentSource.Contains('SWC\VEN_AURA&CID_AWAPO'))
  IsolatedApoInfUsesOnlyHKR=($componentSource.Contains('HKR,Classes\CLSID') -and
    $componentSource.Contains('HKR,AudioEngine\AudioProcessingObjects') -and
    $componentSource -notmatch '(?im)^\s*HKCR,')
  DistinctIsolatedClsids=($componentSource.Contains('{ACE16894-1FF3-42B3-88C2-C06BCB64A44B}') -and
    $componentSource.Contains('{6A4F36AC-3383-408D-9CE4-53B6C350C8AF}') -and
    !$componentSource.Contains('{E47AA197-5291-473D-985C-9221E4AA6381}') -and
    !$componentSource.Contains('{4D805E1C-63A6-4E5C-A736-FAB66F339491}') -and
    $extensionSource.Contains('CaptureCLSID="{ACE16894-1FF3-42B3-88C2-C06BCB64A44B}"') -and
    !$extensionSource.Contains('{E47AA197-5291-473D-985C-9221E4AA6381}'))
  IsolatedCaptureClsidIndependentOfLegacy=($componentSource.Contains('{ACE16894-1FF3-42B3-88C2-C06BCB64A44B}') -and
    $nativeSource.Contains('0xace16894') -and
    !$componentSource.Contains('{E47AA197-5291-473D-985C-9221E4AA6381}'))
  IsolatedRenderClsidIndependentOfLegacy=($componentSource.Contains('{6A4F36AC-3383-408D-9CE4-53B6C350C8AF}') -and
    $nativeSource.Contains('0x6a4f36ac') -and
    !$componentSource.Contains('{4D805E1C-63A6-4E5C-A736-FAB66F339491}'))
  SfxReferencesIsolatedCaptureClsid=($extensionSource.Contains('{ACE16894-1FF3-42B3-88C2-C06BCB64A44B}') -and
    !$extensionSource.Contains('{E47AA197-5291-473D-985C-9221E4AA6381}'))
  NativeIsolatedCaptureCountersCompiled=($nativeSource.Contains('runtime_probe::initialize()') -and
    $nativeSource.Contains('runtime_probe::locked()') -and
    $nativeSource.Contains('runtime_probe::processed(') -and
    $smokeSource.Contains('PASS: isolated capture Initialize/Lock/APOProcess shared counters'))
  TopologySfxMatchesRealtek=[bool]$ks.ReviewedTopoCandidate
  OriginalRealtekKsFxPreserved=[bool]$ks.ExpectedOriginalVendorProperties
  TopologyOnlySfxAddReg=($extensionSource.Contains('RtLineInTopo_C3') -and
    !$extensionSource.Contains('RealtekLineInWave=') -and
    !$extensionSource.Contains('PKEY_CompositeFX_EndpointEffectClsid'))
  WdkValidationSixOfSix=(@($verifyResults|Where-Object{-not $_.Pass}).Count -eq 0)
  ComponentCatalogTestSigned=((Get-AuthenticodeSignature -LiteralPath $cmCat).Status -eq 'Valid')
  TopologyCatalogTestSigned=((Get-AuthenticodeSignature -LiteralPath $exCat).Status -eq 'Valid')
  ComponentDllTestSigned=((Get-AuthenticodeSignature -LiteralPath $dll).Status -eq 'Valid')
  SignedComponentInfMatchesSource=((Get-FileHash $cm -Algorithm SHA256).Hash -eq (Get-FileHash $cmSrc -Algorithm SHA256).Hash)
  SignedExtensionInfMatchesSource=((Get-FileHash $ex -Algorithm SHA256).Hash -eq (Get-FileHash $exSrc -Algorithm SHA256).Hash)
  RealtekHardwareExactAndRunning=($dev.Count -eq 1 -and $dev[0].Status -eq 'OK')
  OriginalRealtekMediaDriverActive=($pnpText -match '(?im)^\s*Driver Name:\s+oem42\.inf\s*$')
  BothOriginalOEMExtensionsActive=($pnpText -match 'oem12\.inf' -and $pnpText -match 'oem26\.inf')
  NoExperimentalDriverBound=($pnpText -notmatch 'AuralWeaveAPO')
  AllFourOEMPackagesBackedUp=(ValidManifest $backup)
  COMOnlyOwnershipUnchanged=[bool]$aud.ComOnlyOwnershipStateMatches
  NoIsolatedComponentStoreTransaction=($null -eq $componentStore.State -and
    @($componentStore.ExistingComponentInfPackages).Count -eq 0)
  NoTopoExtensionStoreTransaction=($null -eq $extensionStore.State -and
    @($extensionStore.ExistingComponentInfPackages).Count -eq 0)
  OEMEFXPreserved=[bool]$aud.Realtek.VendorEfxUnchanged
  SystemEffectsEnabled=($engine.WindowsSystemEffectsDisabled -eq $false)
  AudioEngineProcessAlive=(@($aud.AudiodgPids).Count -ge 1)
  ProtectedAudioBypassNotEnabled=($engine.ProtectedAudioDGTestBypass -eq 'NOT_SET')
  RuntimeProbeManagedSettingRestored=(-not $probeSetting.CurrentlyEnabled -and
    $null -eq $probeSetting.ManagedOwnership)
  RuntimeProbeNotClaimingAudiodgCallbacks=(-not $runtime.AtLeastOneAudiodgProcessing)
  NoFalseRealtimeProcessingClaim=(-not $aud.OriginalEndpointReady -and
    -not $aud.ApoLoadedInAudioDg -and -not $aud.MayBindRealtekDriver)
}
$failed=@($case.GetEnumerator()|Where-Object{-not $_.Value}|ForEach-Object{$_.Key})
$result=[pscustomobject][ordered]@{
  Passed=($failed.Count -eq 0)
  ChecksPassed=($case.Count-$failed.Count)
  ChecksTotal=$case.Count
  Failed=$failed
  Cases=$case
  Wdk=$verifyResults
  OEMBackup=$backups[0].FullName
  PnPBindingAttempted=$false
  RealTimeProcessingConfirmed=$false
  Windows10ProductionShippingReady=$false
  RealtekBindingPermitted=$false
  Note='Passing offline gates does not override Microsoft Windows 10 SoftwareComponent shipping-class guidance or prove PnP/apodg runtime association.'
  NeedValidatedLiveRollback=$true
}
if($AsJson){$result|ConvertTo-Json -Depth 8}else{$result|Format-List}
if($failed.Count){throw ('Isolated APO safety gate failures: '+($failed -join ', '))}
