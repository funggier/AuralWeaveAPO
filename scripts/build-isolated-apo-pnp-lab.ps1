#Requires -Version 5.1
<#
.SYNOPSIS
  Offline signed ROOT-enumerated APO PnP lab package, never matching Realtek.
.DESCRIPTION
  Derive a distinct lab-only hardware ID from the isolated Win10 APO INF and
  reuse the locally test-signed DLL. No PnP installation or registry effects.
#>
[CmdletBinding()]
param([switch]$AsJson)
$ErrorActionPreference='Stop'
$repo=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$sourceInf=Join-Path $repo 'drivers\win10\AuralWeaveAPOComponentIsolated.inf'
$sourceDll=Join-Path $repo 'build\driver\test-signed-win10-isolated\Component\AuralWeaveAPO.dll'
$folder=Join-Path $repo 'build\driver\test-signed-win10-isolated\PnpLab'
$hwid='ROOT\AURALWEAVEAPO_PNP_LAB_20261128'
$wdk='C:\Program Files (x86)\Windows Kits\10'
$verifier=Join-Path $wdk 'Tools\10.0.28000.0\x64\InfVerif.exe'
$inf2cat=Join-Path $wdk 'bin\10.0.28000.0\x86\Inf2Cat.exe'
$signTool=Join-Path $wdk 'bin\10.0.28000.0\x64\signtool.exe'
foreach($p in @($sourceInf,$sourceDll,$verifier,$inf2cat,$signTool)){
 if(!(Test-Path -LiteralPath $p)){throw "Missing: $p"}
}
$source=Get-Content -LiteralPath $sourceInf -Raw -Encoding UTF8
if(!$source.Contains('SWC\VEN_AURA&CID_AWAPO') -or
 !$source.Contains('Class       = AudioProcessingObject') -or
 $source -match '(?im)^\s*HKCR,'){
 throw 'Isolated INF changed; refuse to derive a PnP lab device'
}
$lab=$source.Replace('SWC\VEN_AURA&CID_AWAPO',$hwid).
 Replace('AuralWeaveAPOIsolated.cat','AuralWeaveAPOPnpLab.cat').
 Replace('11/28/2026,0.3.0.0','11/28/2026,0.3.2.0').
 Replace('AuralWeaveAPO Audio Effects Component','AuralWeaveAPO ROOT PnP lab component (NO AUDIO)').
 Replace('OFFLINE LAB ONLY. Not associated with an active audio endpoint.',
 'PNP ROOT-ENUMERATED LAB ONLY. Never match any physical audio endpoint.')
New-Item -ItemType Directory -Path $folder -Force | Out-Null
$inf=Join-Path $folder 'AuralWeaveAPOPnpLab.inf'
$dll=Join-Path $folder 'AuralWeaveAPO.dll'
$cat=Join-Path $folder 'AuralWeaveAPOPnpLab.cat'
foreach($p in @($inf,$dll,$cat)){if(Test-Path $p){Remove-Item -LiteralPath $p -Force}}
[IO.File]::WriteAllText($inf,$lab,[Text.UTF8Encoding]::new($false))
Copy-Item -LiteralPath $sourceDll -Destination $dll
$subject='CN=AuralWeaveAPO Local Test Signing'
$dllSig=Get-AuthenticodeSignature -LiteralPath $dll
$certs=@(Get-ChildItem Cert:\LocalMachine\My|Where-Object{
 $_.Subject -eq $subject -and $_.HasPrivateKey -and $_.NotAfter -gt (Get-Date)
})
if($certs.Count -ne 1 -or $dllSig.Status -ne 'Valid' -or
 $dllSig.SignerCertificate.Thumbprint -ne $certs[0].Thumbprint){
 throw 'Signed test DLL/identity mismatch'
}
$checks=@()
foreach($mode in @('/w','/u','/h')){
 $o=@(& $verifier $mode $inf 2>&1|ForEach-Object{"$_"})
 $code=$LASTEXITCODE
 $checks += [pscustomobject]@{Mode=$mode;Exit=$code;Messages=$o}
 if($code -ne 0){throw ("InfVerif $mode failed: "+($o -join ' | '))}
}
$o=@(& $inf2cat ('/driver:'+$folder) '/os:10_VB_X64' 2>&1|ForEach-Object{"$_"})
if($LASTEXITCODE -ne 0 -or !(Test-Path -LiteralPath $cat)){throw ('Inf2Cat failed: '+($o -join ' | '))}
$o=@(& $signTool sign /fd SHA256 /sm /s My /sha1 $certs[0].Thumbprint $cat 2>&1|ForEach-Object{"$_"})
if($LASTEXITCODE -ne 0){throw ('Catalog signing failed: '+($o -join ' | '))}
$o=@(& $signTool verify /pa $cat 2>&1|ForEach-Object{"$_"})
if($LASTEXITCODE -ne 0 -or (Get-AuthenticodeSignature -LiteralPath $cat).Status -ne 'Valid'){
 throw ('Catalog verification failed: '+($o -join ' | '))
}
$r=[pscustomobject][ordered]@{
 HardwareId=$hwid
 Inf=$inf
 InfSHA256=(Get-FileHash -LiteralPath $inf -Algorithm SHA256).Hash
 DllSHA256=(Get-FileHash -LiteralPath $dll -Algorithm SHA256).Hash
 Catalog=$cat
 CatalogSignature='Valid'
 InfVerif=$checks
 RealtekMatchImpossible=(!$lab.Contains('HDAUDIO\FUNC_01&VEN_10EC') -and
   !$lab.Contains('SWC\VEN_AURA&CID_AWAPO'))
 NoPnpActionPerformed=$true
 NoAudioEndpointAssociated=$true
}
[IO.File]::WriteAllText((Join-Path $folder 'pnp-lab-build-report.json'),
 ($r|ConvertTo-Json -Depth 6),[Text.UTF8Encoding]::new($false))
if($AsJson){$r|ConvertTo-Json -Depth 6}else{$r|Format-List}
