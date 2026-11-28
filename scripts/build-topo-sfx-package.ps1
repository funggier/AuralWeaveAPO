#Requires -Version 5.1
<#
.SYNOPSIS
  Offline InfVerif/Inf2Cat/test-sign the Realtek topology SFX extension candidate.
.DESCRIPTION
  No pnputil /install, no PnP update, no registry writes or audio interruption.
  Requires read-only live OEM FX inspection to match the known Realtek baseline.
#>
[CmdletBinding()]
param([switch]$AsJson)
$ErrorActionPreference='Stop'
$repo=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$audit=(& (Join-Path $PSScriptRoot 'audit-realtek-topology-sfx.ps1') -AsJson) | ConvertFrom-Json
if(!$audit.SafeToBuildOfflineCandidate){throw 'Unexpected Realtek topo FX properties'}
$src=Join-Path $repo 'drivers\win10\AuralWeaveAPORealtekTopoSfxCandidate.inf'
$dest=Join-Path $repo 'build\driver\test-signed-win10-isolated\RealtekTopoSfxCandidate'
$wdk='C:\Program Files (x86)\Windows Kits\10'
$verifier=Join-Path $wdk 'Tools\10.0.28000.0\x64\InfVerif.exe'
$inf2cat=Join-Path $wdk 'bin\10.0.28000.0\x86\Inf2Cat.exe'
$signtool=Join-Path $wdk 'bin\10.0.28000.0\x64\signtool.exe'
foreach($p in @($src,$verifier,$inf2cat,$signtool)){
  if(!(Test-Path -LiteralPath $p)){throw "Missing: $p"}
}
$certSubject='CN=AuralWeaveAPO Local Test Signing'
$certs=@(Get-ChildItem Cert:\LocalMachine\My |
   Where-Object{$_.Subject -eq $certSubject -and $_.HasPrivateKey -and $_.NotAfter -gt (Get-Date)})
if($certs.Count -ne 1){throw 'Expected one valid local test cert'}
New-Item -Path $dest -ItemType Directory -Force|Out-Null
$inf=Join-Path $dest 'AuralWeaveAPORealtekTopoSfxCandidate.inf'
$cat=Join-Path $dest 'AuralWeaveAPORealtekTopoSfxCandidate.cat'
if(Test-Path -LiteralPath $cat){Remove-Item -LiteralPath $cat -Force}
Copy-Item -LiteralPath $src -Destination $inf -Force
$checks=@()
foreach($opt in @('/w','/u','/h')){
  $o=@(& $verifier $opt $inf 2>&1|ForEach-Object{"$_"})
  $c=$LASTEXITCODE
  $checks += [pscustomobject]@{Mode=$opt;Exit=$c;Details=$o}
  if($c -ne 0){throw "InfVerif $opt failed: $($o -join ' | ')"}
}
$catOutput=@(& $inf2cat ('/driver:'+$dest) '/os:10_VB_X64' 2>&1|ForEach-Object{"$_"})
if($LASTEXITCODE -ne 0 -or !(Test-Path -LiteralPath $cat)){
  throw ('Inf2Cat failed: '+($catOutput -join ' | '))
}
$signOutput=@(& $signtool sign /fd SHA256 /sm /s My /sha1 $certs[0].Thumbprint $cat 2>&1|ForEach-Object{"$_"})
if($LASTEXITCODE -ne 0){throw ('CAT signing failed: '+($signOutput -join ' | '))}
$verifyOutput=@(& $signtool verify /pa $cat 2>&1|ForEach-Object{"$_"})
if($LASTEXITCODE -ne 0){throw ('CAT verify failed: '+($verifyOutput -join ' | '))}
$sig=Get-AuthenticodeSignature -LiteralPath $cat
if($sig.Status -ne 'Valid'){throw 'CAT signature not trusted'}
$report=[pscustomobject][ordered]@{
  Package='Offline Realtek 0897 Topology SFX candidate (NOT installed)'
  Target='RtLineInTopo_C3'
  SourceInf=$src
  SourceSha256=(Get-FileHash -LiteralPath $src -Algorithm SHA256).Hash
  SignedPackageInf=$inf
  SignedCatalog=$cat
  CatalogSignature=$sig.Status.ToString()
  InfChecks=$checks
  OriginalOemEfxUnmodified=$true
  SfxIntendedChanges=@('CompositeFX_StreamEffectClsid REG_MULTI_SZ APPEND',
    'SFX_ProcessingModes DEFAULT/SPEECH NOCLOBBER')
  RealtekDriverBound=$false
  LiveAudioProven=$false
}
$reportPath=Join-Path (Split-Path $dest -Parent) 'topo-sfx-package-report.json'
[IO.File]::WriteAllText($reportPath,($report|ConvertTo-Json -Depth 6),[Text.UTF8Encoding]::new($false))
if($AsJson){$report|ConvertTo-Json -Depth 6}else{$report|Format-List}
