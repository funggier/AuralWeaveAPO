#Requires -Version 5.1
<#
.SYNOPSIS
  Read-only report showing whether the APO can process original Line In.
.DESCRIPTION
  Audits original Realtek device's vendor effects, COM-only registration,
  component devices and signature. No device is opened or modified.
#>
[CmdletBinding()]
param([switch]$AsJson)
$ErrorActionPreference='Stop'
$root=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$registration=(& (Join-Path $PSScriptRoot 'register-com-only.ps1') -Action Status -AsJson|ConvertFrom-Json)
$line=(& (Join-Path $PSScriptRoot 'test-linein.ps1') -PreflightOnly -AsJson|ConvertFrom-Json)
$components=@(Get-PnpDevice -Class SoftwareComponent -ErrorAction SilentlyContinue|
 Where-Object{$_.InstanceId -like '*VEN_AURA&CID_AWAPO*'})
$deviceAttached=($registration.AudioEndpointAssociation -ne 'NOT_CONFIGURED')
$codeSigned=($line.LocalDllSignature -eq 'Valid')
$producerName='AuralWeaveAPO'
$cert=@(Get-ChildItem Cert:\CurrentUser\My,Cert:\LocalMachine\My -ErrorAction SilentlyContinue |
 Where-Object {$_.HasPrivateKey -and @($_.EnhancedKeyUsageList|Where-Object{
  $_.FriendlyName -eq 'Code Signing'}).Count -gt 0})
$activationVerified=$false
$ready=($deviceAttached -and $codeSigned -and ($components.Count -gt 0) -and $activationVerified)
$report=[ordered]@{
 Device=$line.EndpointName
 DeviceId=$line.EndpointId
 OS=(Get-CimInstance Win32_OperatingSystem).Caption
 DriverProvider=$line.DriverProvider
 DriverVersion=$line.DriverVersion
 RealtekCompositeEffects=@($line.CompositeEndpointEffects)
 CaptureComRegistered=[bool]$registration.CaptureApoRegistered
 CaptureComponentInstalled=($components.Count -gt 0)
 CaptureApoDllSigned=$codeSigned
 EligibleSigningCertificateFound=($cert.Count -gt 0)
 AudioEngineDriverAssociationConfigured=$deviceAttached
 WindowsEngineActivationVerified=$activationVerified
 RealTimeProcessingConfirmed=$false
 SelectedOriginalInputCanBeProcessedNow=$ready
 Status='NOT_ACTIVE: APO COM registration and offline DSP tests do not attach the DLL to Line In. Signed device-specific extension/component driver and audio-engine verification are still required.'
 Warnings=@('Do not replace Realtek composite effects. Do not disable protected audio or driver signature enforcement.',
 'Shared Line In diagnostic previously returned AUDCLNT_E_DEVICE_IN_USE while another application was using the capture endpoint.')
}
if($AsJson){[pscustomobject]$report|ConvertTo-Json -Depth 5}
else{
 [pscustomobject]$report|Format-List
}