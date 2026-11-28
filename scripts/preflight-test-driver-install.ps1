#Requires -Version 5.1
<#
.SYNOPSIS
  Read-only deployment gate for the test-signed Win10 Realtek APO candidate.
.DESCRIPTION
  Ensures current boot Test Mode, trusted certificate, offline signatures,
  correct Realtek hardware/EFX and backup. No changes to Windows audio.
#>
[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$root=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$signing=Join-Path $root 'build\driver\test-signed-win10'
$status=(& (Join-Path $PSScriptRoot 'check-running-testsigning.ps1')|ConvertFrom-Json)
$subject='CN=AuralWeaveAPO Local Test Signing'
$certs=@(Get-ChildItem Cert:\LocalMachine\My|Where-Object {
 $_.Subject -eq $subject -and $_.HasPrivateKey -and $_.NotAfter -gt (Get-Date)
})
$certGood=$certs.Count -eq 1
$trusted=$false
if($certGood){
 $thumb=$certs[0].Thumbprint
 $rootTrusted=@(Get-ChildItem Cert:\LocalMachine\Root|Where-Object Thumbprint -eq $thumb).Count -eq 1
 $publisherTrusted=@(Get-ChildItem Cert:\LocalMachine\TrustedPublisher|Where-Object Thumbprint -eq $thumb).Count -eq 1
 $trusted=($rootTrusted -and $publisherTrusted)
}
$files=@(
 'Component\AuralWeaveAPO.dll',
 'Component\AuralWeaveAPO.cat',
 'RealtekSfxCandidate\AuralWeaveAPORealtekSfxCandidate.cat'
)
$signatures=@()
foreach($file in $files){
 $path=Join-Path $signing $file
 $signature=if(Test-Path -LiteralPath $path){
  (Get-AuthenticodeSignature -LiteralPath $path).Status.ToString()
 }else{'Missing'}
 $signatures += [pscustomobject]@{File=$file;Status=$signature}
}
$signaturesValid=(@($signatures|Where-Object Status -ne 'Valid').Count -eq 0)
$backups=@(
 'rollback-backup\oem42',
 'rollback-backup\oem43',
 'rollback-backup\linein-fxproperties-original.reg',
 'rollback-backup\realtek-linein-topology-fx-original.reg'
)
$backupReady=(@($backups|Where-Object{!(Test-Path -LiteralPath (Join-Path $signing $_))}).Count -eq 0)
$fxPath='HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\MMDevices\Audio\Capture\{D0A27F27-8F54-4DA7-9CBB-B30667915E18}\FxProperties'
$fxKey='{d04e05a6-594b-4fb6-a80d-01af5eed7d1d},15'
$realtekFxValid=$false
if(Test-Path -LiteralPath $fxPath){
 $values=@((Get-Item $fxPath).GetValue($fxKey,@()))
 $realtekFxValid=($values.Count -eq 1 -and
  $values[0] -ieq '{AB3B404A-B18F-4b4f-B91F-77F2DE95EB18}')
}
$deviceMatches=@(Get-PnpDevice -Class Media -ErrorAction SilentlyContinue|
 Where-Object{$_.InstanceId -like 'HDAUDIO\FUNC_01&VEN_10EC&DEV_0897&SUBSYS_18491897*' -and $_.Status -eq 'OK'}).Count -eq 1
$serviceOk=@(Get-Service Audiosrv,AudioEndpointBuilder|Where-Object Status -eq 'Running').Count -eq 2
$eligible=[bool]($status.RunningKernelTestSigningActive -and $trusted -and
 $signaturesValid -and $backupReady -and $realtekFxValid -and $deviceMatches -and $serviceOk)
[pscustomobject][ordered]@{
 BcdTestSigningConfigured=$status.BcdTestSigningConfigured
 RunningKernelTestSigningActive=$status.RunningKernelTestSigningActive
 SigningCertificatePresent=$certGood
 SigningCertificateTrusted=$trusted
 SignedFiles=$signatures
 RollbackBackupsPresent=$backupReady
 RealtekHardwareMatches=$deviceMatches
 OriginalRealtekFxUnchanged=$realtekFxValid
 WindowsAudioServicesRunning=$serviceOk
 EligibleForControlledDriverInstallAttempt=$eligible
 RealtekApoInstalledByThisTool=$false
 Note='Read-only readiness gate. Even Eligible=true does not prove driver compatibility or permission from Protected Audio Engine.'
}|ConvertTo-Json -Depth 6
