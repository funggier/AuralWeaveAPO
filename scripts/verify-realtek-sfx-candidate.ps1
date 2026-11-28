#Requires -Version 5.1
<#
.SYNOPSIS
  Offline proof of a non-destructive SFX candidate for the observed Realtek Line In.
.DESCRIPTION
  READS live PnP/Realtek keys, validates source INF with WDK and generates an
  UNSIGNED candidate catalog in build/driver. NEVER executes pnputil,
  sets audio registry, changes a Windows service, or installs drivers.
  A pass does not prove audio processing by audiodg.exe.
#>
[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$repo=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$inf=Join-Path $repo 'drivers\win10\AuralWeaveAPORealtekSfxCandidate.inf'
$out=Join-Path $repo 'build\driver\win10-sfx-candidate'
$verifier='C:\Program Files (x86)\Windows Kits\10\Tools\10.0.28000.0\x64\InfVerif.exe'
$inf2cat='C:\Program Files (x86)\Windows Kits\10\bin\10.0.28000.0\x86\Inf2Cat.exe'
$hwid='VEN_10EC&DEV_0897&SUBSYS_18491897'
$interfaceClass='{6994ad04-93ef-11d0-a3cc-00a0c9223196}'
$base='HKLM:\SYSTEM\CurrentControlSet\Control\DeviceClasses\'+$interfaceClass
$fxProp='{D04E05A6-594B-4FB6-A80D-01AF5EED7D1D},15'
$originalVendorClsid='{AB3B404A-B18F-4b4f-B91F-77F2DE95EB18}'
$ownApo='{E47AA197-5291-473D-985C-9221E4AA6381}'
foreach($f in @($inf,$verifier,$inf2cat)){if(!(Test-Path -LiteralPath $f)){
 throw "Build prerequisite missing: $f"
}}
$os=Get-CimInstance Win32_OperatingSystem
if($os.BuildNumber -ne '19045'){
 throw 'Guard: this prototype only describes the inspected Windows 10 22H2 machine.'
}
$matches=@(Get-ChildItem -LiteralPath $base | Where-Object{
 $_.PSChildName -like ('*'+$hwid+'*')
})
if($matches.Count -ne 1){
 throw "Guard: expected one matching Realtek KS device, got $($matches.Count)."
}
$parent=$matches[0]
$wave=Join-Path $parent.PSPath '#RtLineInWave_C3\Device Parameters'
$topo=Join-Path $parent.PSPath '#RtLineInTopo_C3\Device Parameters\FX\0'
if(!(Test-Path -LiteralPath $wave) -or !(Test-Path -LiteralPath $topo)){
 throw 'Guard: physical Realtek Line In wave/topology reference is missing.'
}
$topoKey=Get-Item -LiteralPath $topo
$originalEffect=@($topoKey.GetValue($fxProp,@()))
if($topoKey.GetValueKind($fxProp) -ne 'MultiString' -or
  $originalEffect.Count -ne 1 -or $originalEffect[0] -ine $originalVendorClsid){
 throw 'Guard: vendor effect differs from prior observation.'
}
$waveSfx=Join-Path $wave 'FX\0'
$waveHasFx=(Test-Path -LiteralPath $waveSfx)
$source=Get-Content -LiteralPath $inf -Raw -Encoding UTF8
if($source -notmatch [regex]::Escape('RtLineInWave_C3') -or
   $source -notmatch [regex]::Escape('0x00010008,%CaptureCLSID%') -or
   $source -notmatch [regex]::Escape($ownApo) -or
   $source -notmatch 'DO NOT INSTALL' -or
   $source -match 'PKEY_CompositeFX_EndpointEffectClsid'){
 throw 'Guard: candidate INF differs from the reviewed additive, wave-SFX-only template.'
}
New-Item -ItemType Directory -Force -Path $out | Out-Null
$staged=Join-Path $out (Split-Path $inf -Leaf)
$cat=Join-Path $out 'AuralWeaveAPORealtekSfxCandidate.cat'
if(Test-Path $cat){Remove-Item -LiteralPath $cat -Force}
Copy-Item -LiteralPath $inf -Destination $staged -Force
$verifyOutput=@(& $verifier /w $staged 2>&1 | ForEach-Object{"$_"})
$verifyExit=$LASTEXITCODE
$catOutput=@(& $inf2cat ('/driver:'+$out) '/os:10_VB_X64' 2>&1 | ForEach-Object{"$_"})
$catExit=$LASTEXITCODE
$after=@((Get-Item -LiteralPath $topo).GetValue($fxProp,@()))
$vendorUnchanged=($after.Count -eq 1 -and $after[0] -ieq $originalVendorClsid)
$result=[pscustomobject][ordered]@{
 Target='Windows 10 22H2, Realtek DEV_0897, SUBSYS_18491897'
 RealtekLineInWaveReferenceFound=$true
 RealtekLineInTopoReferenceFound=$true
 ExistingWaveFxStoreBeforeTest=$waveHasFx
 RealtekVendorCompositeEfxClsid=$originalVendorClsid
 RealtekVendorCompositeEfxPreserved=$vendorUnchanged
 CandidateUsesAdditiveCompositeSfx=$true
 CandidateIncludesOriginalEfxModification=$false
 WdkInfVerifPass=($verifyExit -eq 0)
 WdkInf2CatPass=($catExit -eq 0 -and (Test-Path -LiteralPath $cat))
 CatalogSigned=(Test-Path $cat) -and ((Get-AuthenticodeSignature -LiteralPath $cat).Status -eq 'Valid')
 WindowsDriverInstalled=$false
 AudioServiceModified=$false
 LiveAudioActivated=$false
 CanDeployToCurrentLineIn=$false
 RequiredBeforeDeployment=@(
   'Production signing with trusted publisher/approved driver package',
   'Pin/mode association validated against the actual driver and an isolated test audio endpoint',
   'Signed Windows 10 component INF and compatible extension INF',
   'Failure/bypass/uninstall rollback testing and audiodg/Discord/OBS proof'
 )
 Conclusion='Offline syntax/signability can pass, but no valid signature, driver install, or verified audio-engine activation is present. DO NOT INSTALL THIS INF.'
}
$report=Join-Path $out 'sfx-candidate-verification.json'
$result | ConvertTo-Json -Depth 7 | Set-Content -LiteralPath $report -Encoding UTF8
$result | ConvertTo-Json -Depth 7
if(!$vendorUnchanged -or $verifyExit -ne 0 -or $catExit -ne 0){
 throw 'Offline candidate verification failed.'
}
