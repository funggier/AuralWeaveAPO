#Requires -Version 5.1
<#
.SYNOPSIS
 Sign isolated Windows 10 APO prototypes using the machine's local test cert.
.NOTES
 Does NOT install drivers, update Realtek effects, reboot or change audio.
 The test key is never exported. The public cert was installed separately
 in LocalMachine My, Root and TrustedPublisher for this development machine.
#>
[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$root=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$subject='CN=AuralWeaveAPO Local Test Signing'
$toolRoot='C:\Program Files (x86)\Windows Kits\10'
$signtool=Join-Path $toolRoot 'bin\10.0.28000.0\x64\signtool.exe'
$inf2cat=Join-Path $toolRoot 'bin\10.0.28000.0\x86\Inf2Cat.exe'
$dll=Join-Path $root 'build\apo\AuralWeaveAPO.dll'
$destination=Join-Path $root 'build\driver\test-signed-win10'
foreach($f in @($signtool,$inf2cat,$dll)){
 if(!(Test-Path -LiteralPath $f)){throw "Missing signing prerequisite: $f"}
}
$certs=@(Get-ChildItem Cert:\LocalMachine\My | Where-Object{
 $_.Subject -eq $subject -and $_.HasPrivateKey -and $_.NotAfter -gt (Get-Date)
})
if($certs.Count -ne 1){throw 'Expected exactly one valid local AuralWeaveAPO test certificate.'}
$cert=$certs[0]
foreach($store in @('Root','TrustedPublisher')){
 if(!@(Get-ChildItem ('Cert:\LocalMachine\'+$store)|
  Where-Object Thumbprint -eq $cert.Thumbprint).Count){
  throw "Signing cert is not trusted in LocalMachine $store"
 }
}
New-Item -Path $destination -ItemType Directory -Force|Out-Null
$jobs=@(
 @{Name='Component';Source='drivers\win10\AuralWeaveAPOComponent.inf';
   Inf='AuralWeaveAPOComponent.inf';Cat='AuralWeaveAPO.cat';Dll=$true},
 @{Name='RealtekSfxCandidate';Source='drivers\win10\AuralWeaveAPORealtekSfxCandidate.inf';
   Inf='AuralWeaveAPORealtekSfxCandidate.inf';Cat='AuralWeaveAPORealtekSfxCandidate.cat';Dll=$false}
)
$results=@()
foreach($job in $jobs){
 $source=Join-Path $root $job.Source
 if(!(Test-Path $source)){throw "Missing INF source: $source"}
 $folder=Join-Path $destination $job.Name
 New-Item -Path $folder -ItemType Directory -Force|Out-Null
 Get-ChildItem -LiteralPath $folder -File|Remove-Item -Force
 $inf=Join-Path $folder $job.Inf
 $cat=Join-Path $folder $job.Cat
 Copy-Item $source $inf -Force
 $targetDll=$null
 if($job.Dll){
  $targetDll=Join-Path $folder 'AuralWeaveAPO.dll'
  Copy-Item $dll $targetDll -Force
  & $signtool sign /fd SHA256 /sm /s My /sha1 $cert.Thumbprint $targetDll
  if($LASTEXITCODE -ne 0){throw 'DLL signature failed'}
 }
 # File-hash catalog generation MUST happen AFTER signing embedded DLL.
 & $inf2cat ('/driver:'+$folder) /os:10_VB_X64
 if($LASTEXITCODE -ne 0 -or !(Test-Path $cat)){
  throw "Catalog creation failed: $($job.Name)"
 }
 & $signtool sign /fd SHA256 /sm /s My /sha1 $cert.Thumbprint $cat
 if($LASTEXITCODE -ne 0){throw "Catalog signature failed: $($job.Name)"}
 & $signtool verify /pa $cat
 if($LASTEXITCODE -ne 0){throw "Catalog verification failed: $($job.Name)"}
 $catStatus=(Get-AuthenticodeSignature $cat).Status.ToString()
 $dllStatus=if($targetDll){(Get-AuthenticodeSignature $targetDll).Status.ToString()}else{$null}
 if($catStatus -ne 'Valid' -or ($targetDll -and $dllStatus -ne 'Valid')){
  throw "WinTrust failed for $($job.Name): $catStatus / $dllStatus"
 }
 $results += [pscustomobject][ordered]@{
  Package=$job.Name;Inf=$inf;Catalog=$cat;
  CatalogSignature=$catStatus;ApoDllSignature=$dllStatus;
  Installed=$false;LiveProcessingVerified=$false
 }
}
$bootSetting=(& bcdedit /enum '{current}') -join [Environment]::NewLine
$report=[pscustomobject][ordered]@{
 SigningMode='SELF-SIGNED LOCAL TEST, NOT PRODUCTION'
 CertificateSubject=$cert.Subject
 Thumbprint=$cert.Thumbprint
 PrivateKeyNonExportable=$true
 TestSigningBcdConfigured=[bool]($bootSetting -match '(?im)^\s*testsigning\s+Yes\s*$')
 TestSigningCurrentBootActive='NOT PROVEN - reboot required after enabling'
 TrustStores=@('LocalMachine\My','LocalMachine\Root','LocalMachine\TrustedPublisher')
 Packages=$results
 RealtekDriverChanged=$false
 AudioServiceRestarted=$false
 OriginalCaptureAudioProcessed=$false
 Note='Signatures verify locally. Audio processing requires signed driver installation, protected audio compatibility and runtime verification. No installation attempted.'
}
$report|ConvertTo-Json -Depth 6|Set-Content (Join-Path $destination 'signing-report.json') -Encoding UTF8
$report|ConvertTo-Json -Depth 6
