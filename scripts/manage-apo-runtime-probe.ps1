#Requires -Version 5.1
<#
.SYNOPSIS
  Ownership-aware enable/restore for opt-in native APO shared counters.
.DESCRIPTION
  Only touches HKLM\SOFTWARE\AuralWeaveAPO\DiagnosticRuntimeProbeEnabled.
  Never changes driver, Realtek FX, audio endpoints/services, or protected audio.
  Enable before the target audio engine stream starts (not retroactive).
  Restore restores the exact previous DWORD or deletes only our new value.
#>
[CmdletBinding(SupportsShouldProcess=$true,ConfirmImpact='High')]
param([ValidateSet('Status','Enable','Restore')][string]$Action='Status',
      [switch]$AsJson)
$ErrorActionPreference='Stop'
$reg='HKLM:\SOFTWARE\AuralWeaveAPO'
$name='DiagnosticRuntimeProbeEnabled'
$root=Join-Path $env:ProgramData 'AuralWeaveAPO'
$manifest=Join-Path $root 'runtime-probe-setting.json'
function Snapshot {
  $exists=$false;$value=$null;$kind=$null
  if(Test-Path -LiteralPath $reg) {
    $key=Get-Item -LiteralPath $reg
    if($key.GetValueNames() -contains $name) {
      $exists=$true
      $kind=$key.GetValueKind($name).ToString()
      $value=$key.GetValue($name)
    }
    $key.Close()
  }
  return [pscustomobject]@{Exists=$exists;Kind=$kind;Value=$value}
}
function Save($item) {
  New-Item -Path $root -ItemType Directory -Force | Out-Null
  $temp=$manifest+'.tmp'
  [IO.File]::WriteAllText($temp,($item|ConvertTo-Json -Depth 5),[Text.UTF8Encoding]::new($false))
  Move-Item -LiteralPath $temp -Destination $manifest -Force
}
function Read-State {
  if(!(Test-Path -LiteralPath $manifest)){return $null}
  return (Get-Content -LiteralPath $manifest -Raw -Encoding UTF8 |ConvertFrom-Json)
}
function IsAdmin {
  $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
  return ([Security.Principal.WindowsPrincipal]$identity).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator)
}
$previous=Read-State
$observed=Snapshot
if($Action -eq 'Status') {
  $result=[pscustomobject]@{
    Action=$Action
    CurrentlyEnabled=($observed.Exists -and $observed.Kind -eq 'DWord' -and $observed.Value -eq 1)
    CurrentValue=$observed
    ManagedOwnership=$previous
    AudioDriverAttachedByThisScript=$false
  }
  if($AsJson){$result|ConvertTo-Json -Depth 6}else{$result|Format-List}
  return
}
if(!(IsAdmin)){throw 'Requires elevated PowerShell'}
if($Action -eq 'Enable') {
  if($previous){throw 'Probe transaction already exists; inspect Status or Restore first'}
  if($observed.Exists -and $observed.Kind -ne 'DWord'){
    throw 'Probe value has foreign/non-DWORD type; refuse to change it'
  }
  if($observed.Exists -and $observed.Value -eq 1){
    throw 'Probe already enabled without ownership record; do not take over'
  }
  $a=(& (Join-Path $PSScriptRoot 'audit-win10-apo-deployment.ps1') -AsJson)|ConvertFrom-Json
  if(!$a.Realtek.VendorEfxUnchanged){throw 'Original Realtek EFX changed; refusing probe configuration'}
  if(!$PSCmdlet.ShouldProcess($reg+'\'+$name,'Set opt-in native diagnostics only; no driver changes')){return}
  $state=[pscustomobject][ordered]@{
    Action='EnableRuntimeProbe'
    State='PENDING'
    Original=$observed
    At=(Get-Date).ToString('o')
    Note='No audio service, endpoint, driver or Protected Audio setting touched.'
  }
  Save $state
  try {
    if(!(Test-Path -LiteralPath $reg)){New-Item -Path $reg -Force|Out-Null}
    New-ItemProperty -LiteralPath $reg -Name $name -Value 1 -PropertyType DWord -Force|Out-Null
    $verify=Snapshot
    if(!$verify.Exists -or $verify.Kind -ne 'DWord' -or $verify.Value -ne 1){
      throw 'Runtime probe DWORD did not persist'
    }
    $state.State='ACTIVE';Save $state
  }catch{throw ('Probe may be partially configured. Use Restore: '+$_.Exception.Message)}
  $result=[pscustomobject]@{Action='Enable';Enabled=$true;Restorable=$true;DriverAttached=$false}
  if($AsJson){$result|ConvertTo-Json}else{$result|Format-List}
  return
}
if($Action -eq 'Restore') {
  if(!$previous -or $previous.Action -ne 'EnableRuntimeProbe' -or
     $previous.State -notin @('PENDING','ACTIVE')){
    throw 'No owned runtime probe transaction; refuse unknown changes'
  }
  if($observed.Exists -and ($observed.Kind -ne 'DWord' -or $observed.Value -ne 1)){
    throw 'Current probe value differs from owned setting. Manual review required.'
  }
  if(!$PSCmdlet.ShouldProcess($reg+'\'+$name,'Restore exact pre-test runtime probe value')){return}
  if($previous.Original.Exists) {
    if($previous.Original.Kind -ne 'DWord'){throw 'Backed up value was not DWORD'}
    New-ItemProperty -LiteralPath $reg -Name $name -PropertyType DWord -Value ([int]$previous.Original.Value) -Force|Out-Null
  } elseif($observed.Exists) {
    Remove-ItemProperty -LiteralPath $reg -Name $name -ErrorAction Stop
  }
  $verify=Snapshot
  if($verify.Exists -ne $previous.Original.Exists -or
     ($verify.Exists -and ($verify.Kind -ne $previous.Original.Kind -or
       $verify.Value -ne $previous.Original.Value))){
    throw 'Probe setting did not restore exactly; ownership manifest kept'
  }
  Remove-Item -LiteralPath $manifest -Force
  $result=[pscustomobject]@{Action='Restore';Restored=$true;Original=$verify;DriverAttached=$false}
  if($AsJson){$result|ConvertTo-Json -Depth 5}else{$result|Format-List}
}
