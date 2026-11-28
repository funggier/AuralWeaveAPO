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
# Read-only verification of loaded modules in the CURRENT Windows audio
# engine process. This is not a substitute for confirmed APOProcess callbacks.
$engineProcesses=@(Get-Process -Name audiodg -ErrorAction SilentlyContinue)
$audiodgPids=@($engineProcesses|ForEach-Object{$_.Id})
$moduleInspectionAvailable=$true
$apoModuleFound=$false
foreach($audioProcess in $engineProcesses){
 try{
  $installed=@($audioProcess.Modules|Where-Object{
   $_.ModuleName -ieq 'AuralWeaveAPO.dll'})
  if($installed.Count -gt 0){$apoModuleFound=$true}
 }catch{
  $moduleInspectionAvailable=$false
 }
}
# Read the Windows shared-mode effects master switch. A value of 1
# disables all SysFX even after a correctly signed APO has been installed.
# This is diagnostic only, never changed by this script.
$sysFxStore='HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\MMDevices\Audio\Capture\{D0A27F27-8F54-4DA7-9CBB-B30667915E18}\FxProperties'
$sysFxKey='{1da5d803-d492-4edd-8c23-e0c0ffee7f0e},5'
$sysFxDisabled=$null
if(Test-Path -LiteralPath $sysFxStore) {
 $key=Get-Item -LiteralPath $sysFxStore
 if($key.GetValueNames() -contains $sysFxKey){
  $sysFxDisabled=([int]$key.GetValue($sysFxKey) -eq 1)
 }
}
$protectedAudioBypassValue='NOT_SET'
$audioRoot='HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Audio'
if(Test-Path -LiteralPath $audioRoot){
 $protectedAudioBypassValue=(Get-Item -LiteralPath $audioRoot).GetValue(
  'DisableProtectedAudioDG','NOT_SET')
}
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
 AudiodgProcessIds=$audiodgPids
 AudiodgModuleInspectionAvailable=$moduleInspectionAvailable
 ApoDllModuleLoadedInAudiodg=$apoModuleFound
 CaptureComponentInstalled=($components.Count -gt 0)
 CaptureApoDllSigned=$codeSigned
 EligibleSigningCertificateFound=($cert.Count -gt 0)
 AudioEngineDriverAssociationConfigured=$deviceAttached
 WindowsSystemEffectsDisabled=$sysFxDisabled
 ProtectedAudioDGTestBypass=$protectedAudioBypassValue
 WindowsEngineActivationVerified=$activationVerified
 RealTimeProcessingConfirmed=$false
 SelectedOriginalInputCanBeProcessedNow=$ready
 Status='NOT_ACTIVE: Realtek Line In is not associated with a verified signed AuralWeaveAPO driver. A loaded DLL module alone would not prove APOProcess for this endpoint.'
 Warnings=@('Do not replace Realtek composite effects. Do not disable protected audio or driver signature enforcement.',
 'Shared Line In diagnostic previously returned AUDCLNT_E_DEVICE_IN_USE while another application was using the capture endpoint.')
}
if($AsJson){[pscustomobject]$report|ConvertTo-Json -Depth 5}
else{
 [pscustomobject]$report|Format-List
}