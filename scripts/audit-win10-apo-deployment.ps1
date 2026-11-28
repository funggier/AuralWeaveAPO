#Requires -Version 5.1
<#
.SYNOPSIS
  Read-only Win10 Realtek Line In APO deployment audit and durable local evidence.
.DESCRIPTION
  Records COM ownership, signed INF/DLL identity, Realtek vendor EFX, original
  wave FX key presence, WDK modern-isolation check, and audio engine state.
  Does not stage or install a driver, change COM, restart services, or touch FX.
#>
[CmdletBinding()]
param(
  [switch]$AsJson,
  [string]$ReportPath
)
$ErrorActionPreference='Stop'
$repo=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$stage=Join-Path $repo 'build\driver\test-signed-win10'
$component=Join-Path $stage 'Component'
$extension=Join-Path $stage 'RealtekSfxCandidate'
$clsids=@('{E47AA197-5291-473D-985C-9221E4AA6381}',
          '{4D805E1C-63A6-4E5C-A736-FAB66F339491}')
$vendor='{AB3B404A-B18F-4b4f-B91F-77F2DE95EB18}'
$comState=Join-Path $env:ProgramData 'AuralWeaveAPO\com-only.json'
$endpointPath='HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\MMDevices\Audio\Capture\{D0A27F27-8F54-4DA7-9CBB-B30667915E18}\FxProperties'
$compositeName='{d04e05a6-594b-4fb6-a80d-01af5eed7d1d},15'
$ksRoot='HKLM:\SYSTEM\CurrentControlSet\Control\DeviceClasses\{6994ad04-93ef-11d0-a3cc-00a0c9223196}'
$realtekDevice='VEN_10EC&DEV_0897&SUBSYS_18491897'
function ComPath([string]$clsid,[Microsoft.Win32.RegistryView]$view) {
  $root=[Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine,$view)
  try {
    $k=$root.OpenSubKey(('SOFTWARE\Classes\CLSID\'+$clsid+'\InprocServer32'))
    if(!$k){return $null}
    try {return [string]$k.GetValue('')} finally {$k.Dispose()}
  } finally {$root.Dispose()}
}
function ValueList([string]$path,[string]$name) {
  if(!(Test-Path -LiteralPath $path)){return @()}
  $k=Get-Item -LiteralPath $path
  try {return @($k.GetValue($name,@())|Where-Object{$_})}
  finally {$k.Close()}
}
function FileEvidence([string]$p) {
  if(!(Test-Path -LiteralPath $p)){return [pscustomobject]@{Exists=$false;Path=$p}}
  return [pscustomobject]@{
    Exists=$true
    Path=$p
    SHA256=(Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash
    Authenticode=(Get-AuthenticodeSignature -LiteralPath $p).Status.ToString()
  }
}
function Get-RealtekSnapshot {
  $matches=@(Get-ChildItem -LiteralPath $ksRoot -ErrorAction SilentlyContinue |
    Where-Object{$_.PSChildName -like ('*'+$realtekDevice+'*')})
  $topo=$null
  $wave=$null
  if($matches.Count -eq 1) {
    $topo=Join-Path $matches[0].PSPath '#RtLineInTopo_C3\Device Parameters\FX\0'
    $wave=Join-Path $matches[0].PSPath '#RtLineInWave_C3\Device Parameters\FX\0'
  }
  $endpointValues=@(ValueList $endpointPath $compositeName)
  $topoValues=@()
  if($topo){$topoValues=@(ValueList $topo $compositeName)}
  return [pscustomobject]@{
    KsDeviceMatches=$matches.Count
    EndpointFxKeyPresent=(Test-Path -LiteralPath $endpointPath)
    EndpointCompositeEfx=$endpointValues
    TopologyFxKeyPresent=([bool]$topo -and (Test-Path -LiteralPath $topo))
    TopologyCompositeEfx=$topoValues
    WaveFx0Present=([bool]$wave -and (Test-Path -LiteralPath $wave))
    VendorEfxUnchanged=($endpointValues.Count -eq 1 -and $topoValues.Count -eq 1 -and
      $endpointValues[0] -ieq $vendor -and $topoValues[0] -ieq $vendor)
  }
}
$os=Get-CimInstance Win32_OperatingSystem
$admin=[Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
$preflight=(& (Join-Path $PSScriptRoot 'preflight-test-driver-install.ps1') | ConvertFrom-Json)
$engine=(& (Join-Path $PSScriptRoot 'check-audio-engine.ps1') -AsJson | ConvertFrom-Json)
$realtek=Get-RealtekSnapshot
$oldState=$null
if(Test-Path -LiteralPath $comState) {
  $oldState=Get-Content -LiteralPath $comState -Raw -Encoding UTF8 | ConvertFrom-Json
}
$comInfo=@()
foreach($clsid in $clsids){
  $comInfo += [pscustomobject]@{
    CLSID=$clsid
    Native64Path=(ComPath $clsid ([Microsoft.Win32.RegistryView]::Registry64))
    WOW6432Path=(ComPath $clsid ([Microsoft.Win32.RegistryView]::Registry32))
    AudioEngineLegacyKeyPresent=(Test-Path -LiteralPath ('HKLM:\SOFTWARE\Classes\AudioEngine\AudioProcessingObjects\'+$clsid))
  }
}
$installed=if($comInfo[0].Native64Path){FileEvidence $comInfo[0].Native64Path}else{$null}
$stateOwnsCom=$false
if($oldState -and $installed -and $installed.Exists -and
    $oldState.InstallType -eq 'COM_ONLY_NO_ENDPOINT' -and
    $oldState.InstalledPath -ieq $installed.Path -and
    $oldState.Sha256 -eq $installed.SHA256 -and
    $comInfo[1].Native64Path -ieq $installed.Path) {
  $stateOwnsCom=$true
}
$componentInf=FileEvidence (Join-Path $component 'AuralWeaveAPOComponent.inf')
$extensionInf=FileEvidence (Join-Path $extension 'AuralWeaveAPORealtekSfxCandidate.inf')
$signedDll=FileEvidence (Join-Path $component 'AuralWeaveAPO.dll')
$componentCat=FileEvidence (Join-Path $component 'AuralWeaveAPO.cat')
$extensionCat=FileEvidence (Join-Path $extension 'AuralWeaveAPORealtekSfxCandidate.cat')
$sourceComponent=FileEvidence (Join-Path $repo 'drivers\win10\AuralWeaveAPOComponent.inf')
$sourceExtension=FileEvidence (Join-Path $repo 'drivers\win10\AuralWeaveAPORealtekSfxCandidate.inf')
$packagesMatch=($componentInf.Exists -and $extensionInf.Exists -and
  $componentInf.SHA256 -eq $sourceComponent.SHA256 -and
  $extensionInf.SHA256 -eq $sourceExtension.SHA256)
$swc=@(Get-PnpDevice -Class SoftwareComponent -ErrorAction SilentlyContinue |
   Where-Object {$_.InstanceId -like '*VEN_AURA&CID_AWAPO*'})
$wdkVerifier='C:\Program Files (x86)\Windows Kits\10\Tools\10.0.28000.0\x64\InfVerif.exe'
$checks=@()
if(Test-Path -LiteralPath $wdkVerifier){
  foreach($p in @($componentInf,$extensionInf)){
    if($p.Exists) {
      $result=@(& $wdkVerifier /w $p.Path 2>&1 | ForEach-Object {"$_"})
      $code=$LASTEXITCODE
      $ids=@($result | Select-String -Pattern 'ERROR\((\d+)\)' -AllMatches |
        ForEach-Object{$_.Matches} | ForEach-Object {$_.Groups[1].Value} | Sort-Object -Unique)
      $checks += [pscustomobject]@{Inf=$p.Path;Pass=($code -eq 0);ExitCode=$code;ErrorCodes=$ids}
    }
  }
}
$componentVerif=if($checks.Count -gt 0){$checks[0]}else{$null}
$extensionVerif=if($checks.Count -gt 1){$checks[1]}else{$null}
$reasons=New-Object System.Collections.Generic.List[string]
if(!$realtek.VendorEfxUnchanged){$reasons.Add('Realtek OEM EFX differs from known original')}
if(!$preflight.EligibleForControlledDriverInstallAttempt){$reasons.Add('Kernel signing / signature / OEM backup preflight failed')}
if(!$packagesMatch){$reasons.Add('Test-signed packages differ from current source INF')}
if($swc.Count -gt 0){$reasons.Add('AuralWeave component already bound; ownership unknown')}
if(@($comInfo | Where-Object {$_.Native64Path -or $_.WOW6432Path}).Count -gt 0){
  $reasons.Add('COM-only registration shares the INF CLSIDs; an ownership-aware handoff is required before binding')
}
if(!$stateOwnsCom){$reasons.Add('COM-only registration is not demonstrably owned by the known management state')}
if($componentVerif -and !$componentVerif.Pass){
  $reasons.Add('Windows 10 component INF fails current WDK isolation rules (legacy HKCR)')
}
$reasons.Add('Realtek KS pin/mode runtime coexistence not yet validated')
$reasons.Add('Realtek-bound install/uninstall automatic rollback and live audiodg callbacks not yet validated')
$stageAllowed=($os.BuildNumber -eq '19045' -and
  $admin.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) -and
  $preflight.EligibleForControlledDriverInstallAttempt -and
  $packagesMatch -and $signedDll.Authenticode -eq 'Valid' -and
  $componentCat.Authenticode -eq 'Valid' -and
  $realtek.VendorEfxUnchanged -and $swc.Count -eq 0)
$report=[pscustomobject][ordered]@{
  Timestamp=(Get-Date).ToString('o')
  RepoCommit=(& git -C $repo rev-parse HEAD).Trim()
  OsBuild=$os.BuildNumber
  Elevated=$admin.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
  RunningKernelTestSigningActive=[bool]$preflight.RunningKernelTestSigningActive
  PreflightGate=[bool]$preflight.EligibleForControlledDriverInstallAttempt
  Realtek=$realtek
  ComRegistration=$comInfo
  ComOnlyOwnershipStateMatches=$stateOwnsCom
  ComOnlyInstalledDll=$installed
  SignedComponentDll=$signedDll
  SignedComponentCat=$componentCat
  SignedExtensionCat=$extensionCat
  ComponentInf=$componentInf
  ExtensionInf=$extensionInf
  SignedInfSourceHashesMatch=$packagesMatch
  ModernInfVerif=$checks
  AuralWeaveSoftwareComponentInstances=@($swc | ForEach-Object{$_.InstanceId})
  AudiodgPids=@($engine.AudiodgProcessIds)
  ApoLoadedInAudioDg=[bool]$engine.ApoDllModuleLoadedInAudiodg
  OriginalEndpointReady=[bool]$engine.SelectedOriginalInputCanBeProcessedNow
  MayStageComponentPackageOnly=[bool]$stageAllowed
  MayBindRealtekDriver=$false
  BindingBlockers=@($reasons)
  RegistryOrAudioModified=$false
}
if($ReportPath) {
  $folder=Split-Path -Parent $ReportPath
  if(!(Test-Path -LiteralPath $folder)){New-Item -ItemType Directory -Path $folder -Force|Out-Null}
  [IO.File]::WriteAllText($ReportPath,($report|ConvertTo-Json -Depth 9),
    [Text.UTF8Encoding]::new($false))
}
if($AsJson){$report|ConvertTo-Json -Depth 9}
else{$report|Format-List}
