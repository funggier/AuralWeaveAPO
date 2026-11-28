#Requires -Version 5.1
<#
.SYNOPSIS
  Build the signed ROOT-only parent AddComponent extension INF for rollback experiments.
.DESCRIPTION
  NO hardware installation; this package matches only the unique existing
  ROOT\AURALWEAVEAPO_PNP_LAB_20261128 test HWID, never Realtek.
#>
[CmdletBinding()]
param([switch]$AsJson)
$ErrorActionPreference='Stop'
$repo=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$src=Join-Path $repo 'drivers\win10\AuralWeaveAPORootChildLinkLab.inf'
$dst=Join-Path $repo 'build\driver\test-signed-win10-isolated\RootChildLinkLab'
$wdk='C:\Program Files (x86)\Windows Kits\10'
$v=Join-Path $wdk 'Tools\10.0.28000.0\x64\InfVerif.exe'
$i=Join-Path $wdk 'bin\10.0.28000.0\x86\Inf2Cat.exe'
$s=Join-Path $wdk 'bin\10.0.28000.0\x64\signtool.exe'
foreach($p in @($src,$v,$i,$s)){if(!(Test-Path -LiteralPath $p)){throw "Missing: $p"}}
$t=Get-Content -LiteralPath $src -Raw -Encoding UTF8
if(!$t.Contains('ROOT\AURALWEAVEAPO_PNP_LAB_20261128') -or
   !$t.Contains('Class       = Extension') -or
   !$t.Contains('AddComponent = AuralWeaveAPO,,ChildAPO_Install') -or
   !$t.Contains('ComponentIDs = VEN_AURA&CID_AWAPO') -or
   $t -match '(?im)^[^;]*HDAUDIO\\' -or
   $t -match '(?im)^[^;]*SWC\\' -or
   $t -match '(?im)^[^;]*AddInterface\s*=') {
 throw 'Unsafe extension INF: not restricted to synthetic ROOT-only device'
}
$certs=@(Get-ChildItem Cert:\LocalMachine\My|Where-Object{
 $_.Subject -eq 'CN=AuralWeaveAPO Local Test Signing' -and $_.HasPrivateKey -and
 $_.NotAfter -gt (Get-Date)
})
if($certs.Count -ne 1){throw 'Local test signing identity missing/ambiguous'}
New-Item -ItemType Directory -Path $dst -Force|Out-Null
$inf=Join-Path $dst 'AuralWeaveAPORootChildLinkLab.inf'
$cat=Join-Path $dst 'AuralWeaveAPORootChildLinkLab.cat'
if(Test-Path -LiteralPath $cat){Remove-Item -LiteralPath $cat -Force}
Copy-Item -LiteralPath $src -Destination $inf -Force
$checks=@()
foreach($mode in @('/w','/u','/h')){
 $result=@(& $v $mode $inf 2>&1|ForEach-Object{"$_"})
 $ec=$LASTEXITCODE
 $checks += [pscustomobject]@{Mode=$mode;ExitCode=$ec;Errors=$result}
 if($ec -ne 0){throw ('INF verification failed '+$mode+': '+($result -join ' | '))}
}
$result=@(& $i ('/driver:'+$dst) '/os:10_VB_X64' 2>&1|ForEach-Object{"$_"})
if($LASTEXITCODE -ne 0 -or !(Test-Path -LiteralPath $cat)){
 throw ('Inf2Cat failed: '+($result -join ' | '))
}
$result=@(& $s sign /fd SHA256 /sm /s My /sha1 $certs[0].Thumbprint $cat 2>&1|ForEach-Object{"$_"})
if($LASTEXITCODE -ne 0){throw ('Signing failed: '+($result -join ' | '))}
$result=@(& $s verify /pa $cat 2>&1|ForEach-Object{"$_"})
if($LASTEXITCODE -ne 0 -or (Get-AuthenticodeSignature -LiteralPath $cat).Status -ne 'Valid'){
 throw ('Signature verification failed: '+($result -join ' | '))
}
$report=[pscustomobject]@{
 Package='Synthetic ROOT-only Extension PnP test'
 Inf=$inf
 Catalog=$cat
 InfSHA256=(Get-FileHash -LiteralPath $inf -Algorithm SHA256).Hash
 CatalogSignature='Valid'
 InfChecks=$checks
 RealtekHardwareMatchImpossible=$true
 NoPnpActionPerformed=$true
}
[IO.File]::WriteAllText((Join-Path $dst 'build-report.json'),
  ($report|ConvertTo-Json -Depth 6),[Text.UTF8Encoding]::new($false))
if($AsJson){$report|ConvertTo-Json -Depth 6}else{$report|Format-List}
