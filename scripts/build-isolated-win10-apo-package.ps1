#Requires -Version 5.1
<#
.SYNOPSIS
  Build and self-sign the isolated AudioProcessingObject-class Win10 APO component.
.DESCRIPTION
  Offline only. Copies an already-test-signed native DLL, validates the new
  HKR/class AudioProcessingObject INF, generates catalog AFTER DLL signing,
  test-signs catalog with existing machine-local nonexportable signing identity.
  Does NOT run pnputil, register COM, or touch any audio endpoint.
#>
[CmdletBinding()]
param([switch]$AsJson)
$ErrorActionPreference='Stop'
$repo=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$srcInf=Join-Path $repo 'drivers\win10\AuralWeaveAPOComponentIsolated.inf'
$srcDll=Join-Path $repo 'build\apo\AuralWeaveAPO.dll'
$dst=Join-Path $repo 'build\driver\test-signed-win10-isolated\Component'
$toolsRoot='C:\Program Files (x86)\Windows Kits\10'
$verifier=Join-Path $toolsRoot 'Tools\10.0.28000.0\x64\InfVerif.exe'
$inf2cat=Join-Path $toolsRoot 'bin\10.0.28000.0\x86\Inf2Cat.exe'
$signtool=Join-Path $toolsRoot 'bin\10.0.28000.0\x64\signtool.exe'
$certSubject='CN=AuralWeaveAPO Local Test Signing'
foreach($p in @($srcInf,$srcDll,$verifier,$inf2cat,$signtool)) {
  if(!(Test-Path -LiteralPath $p)){throw "Missing prerequisite: $p"}
}
$os=Get-CimInstance Win32_OperatingSystem
if($os.BuildNumber -ne '19045' -or ![Environment]::Is64BitProcess){
  throw 'Offline build target requires Windows 10 19045 with 64-bit PowerShell'
}
$sourceText=Get-Content -LiteralPath $srcInf -Raw -Encoding UTF8
foreach($guard in @('Class       = AudioProcessingObject',
                    'ClassGuid   = {5989fce8-9cd0-467d-8a6a-5419e31529d4}',
                    'HKR,Classes\CLSID\%CaptureCLSID%',
                    'HKR,AudioEngine\AudioProcessingObjects\%CaptureCLSID%',
                    'SWC\VEN_AURA&CID_AWAPO',
                    'CaptureCLSID          = "{ACE16894-1FF3-42B3-88C2-C06BCB64A44B}"',
                    'RenderCLSID           = "{6A4F36AC-3383-408D-9CE4-53B6C350C8AF}"')) {
 if(!$sourceText.Contains($guard)){throw "Source INF does not match reviewed isolated candidate: $guard"}
}
if($sourceText.Contains('{E47AA197-5291-473D-985C-9221E4AA6381}') -or
   $sourceText.Contains('{4D805E1C-63A6-4E5C-A736-FAB66F339491}')){
  throw 'HKR INF must not reuse legacy globally registered CLSIDs'
}
if($sourceText -match '(?im)^\s*HKCR\s*,'){
  throw 'Isolated INF contains global HKCR AddReg'
}
$dllSig=Get-AuthenticodeSignature -LiteralPath $srcDll
# Source is a newly-built native DLL, deliberately not the old signed staging copy.
# Only the isolated staged copy is signed; never touch the installed COM-only DLL.
$certs=@(Get-ChildItem Cert:\LocalMachine\My|Where-Object{
  $_.Subject -eq $certSubject -and $_.HasPrivateKey -and $_.NotAfter -gt (Get-Date)
})
if($certs.Count -ne 1){throw 'Expected exactly one valid local test signing certificate'}
foreach($store in @('Root','TrustedPublisher')) {
 if(!@(Get-ChildItem ('Cert:\LocalMachine\'+$store) | Where-Object Thumbprint -eq $certs[0].Thumbprint).Count) {
  throw "Test signing identity is not in LocalMachine\$store"
 }
}
New-Item -ItemType Directory -Path $dst -Force | Out-Null
$inf=Join-Path $dst 'AuralWeaveAPOComponentIsolated.inf'
$dll=Join-Path $dst 'AuralWeaveAPO.dll'
$cat=Join-Path $dst 'AuralWeaveAPOIsolated.cat'
foreach($stale in @($cat,$inf,$dll)){
  if(Test-Path -LiteralPath $stale){Remove-Item -LiteralPath $stale -Force}
}
Copy-Item -LiteralPath $srcInf -Destination $inf
Copy-Item -LiteralPath $srcDll -Destination $dll
if((Get-FileHash $srcDll -Algorithm SHA256).Hash -ne (Get-FileHash $dll -Algorithm SHA256).Hash){
  throw 'Copied native DLL differs from source'
}
# Sign the DLL before generating a catalog; INF2CAT hashes the signed binary.
$dllSignOutput=@(& $signtool sign /fd SHA256 /sm /s My /sha1 $certs[0].Thumbprint $dll 2>&1|ForEach-Object{"$_"})
if($LASTEXITCODE -ne 0){throw ('Staged DLL signing failed: '+($dllSignOutput -join ' | '))}
if((Get-AuthenticodeSignature -LiteralPath $dll).Status -ne 'Valid'){
  throw 'Staged DLL WinTrust verification failed'
}
$checks=@()
foreach($arg in @('/w','/u','/h')){
  $output=@(& $verifier $arg $inf 2>&1|ForEach-Object{"$_"})
  $exit=$LASTEXITCODE
  $checks += [pscustomobject]@{Mode=$arg;ExitCode=$exit;Errors=$output}
  if($exit -ne 0){throw ("InfVerif "+$arg+" failed: "+($output -join ' | '))}
}
$catOutput=@(& $inf2cat ('/driver:'+$dst) '/os:10_VB_X64' 2>&1|ForEach-Object{"$_"})
$catExit=$LASTEXITCODE
if($catExit -ne 0 -or !(Test-Path $cat)){
  throw ('Inf2Cat failed: '+($catOutput -join ' | '))
}
$signOutput=@(& $signtool sign /fd SHA256 /sm /s My /sha1 $certs[0].Thumbprint $cat 2>&1|ForEach-Object{"$_"})
$signExit=$LASTEXITCODE
if($signExit -ne 0){throw ('CAT signing failed: '+($signOutput -join ' | '))}
$verifyOutput=@(& $signtool verify /pa $cat 2>&1|ForEach-Object{"$_"})
if($LASTEXITCODE -ne 0){throw ('CAT verification failed: '+($verifyOutput -join ' | '))}
$catSig=Get-AuthenticodeSignature -LiteralPath $cat
if($catSig.Status -ne 'Valid' -or
    (Get-AuthenticodeSignature -LiteralPath $dll).Status -ne 'Valid'){
  throw 'WinTrust signature invalid'
}
$report=[pscustomobject][ordered]@{
  Purpose='Windows 10 19045 AudioProcessingObject-class offline candidate'
  SourceInf=$srcInf
  SourceInfSha256=(Get-FileHash -LiteralPath $srcInf -Algorithm SHA256).Hash
  StagedInf=$inf
  StagedInfSha256=(Get-FileHash -LiteralPath $inf -Algorithm SHA256).Hash
  DllSha256=(Get-FileHash -LiteralPath $dll -Algorithm SHA256).Hash
  Catalog=$cat
  CatalogSignature=$catSig.Status.ToString()
  DllSignature='Valid'
  ModernVerification=$checks
  Inf2CatPass=$true
  SigningMode='Local self-signed TEST; NOT production / WHQL'
  PublishedDriverInf=$null
  PnpComponentInstalled=$false
  RealtekDeviceBound=$false
  RealTimeAudioVerified=$false
  OriginalRealtekFxModified=$false
}
$reportPath=Join-Path (Split-Path -Parent $dst) 'isolated-package-report.json'
[IO.File]::WriteAllText($reportPath,($report|ConvertTo-Json -Depth 7),
 [Text.UTF8Encoding]::new($false))
if($AsJson){$report|ConvertTo-Json -Depth 7}else{$report|Format-List}
