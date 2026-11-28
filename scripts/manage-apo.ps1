#Requires -Version 5.1
[CmdletBinding(SupportsShouldProcess=$true,ConfirmImpact='High')]
param(
    [ValidateSet('List','Status','Install','Uninstall','SetGain')][string]$Action='List',
    [string]$EndpointId,
    [ValidateSet('Capture','Render')][string]$Direction='Capture',
    [ValidateRange(0,400)][int]$GainPercent=100,
    [string]$DllPath,
    [switch]$ExperimentalEndpointOverride,
    [switch]$AllowUnsigned
)
$ErrorActionPreference='Stop'
$root=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
if (!$DllPath) {$DllPath=Join-Path $root 'build\apo\AuralWeaveAPO.dll'}
$installDir=Join-Path $env:ProgramFiles 'AuralWeaveAPO'
$installedDll=Join-Path $installDir 'AuralWeaveAPO.dll'
$stateDir=Join-Path $env:ProgramData 'AuralWeaveAPO'
$statePath=Join-Path $stateDir 'endpoints.json'
$fxValue='{d04e05a6-594b-4fb6-a80d-01af5eed7d1d},7'
$clsids=@{
 Capture='{E47AA197-5291-473D-985C-9221E4AA6381}'
 Render='{4D805E1C-63A6-4E5C-A736-FAB66F339491}'
}
function Is-Admin {
 $id=[Security.Principal.WindowsIdentity]::GetCurrent()
 return ([Security.Principal.WindowsPrincipal]$id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}
function Get-Endpoints {
 foreach($dev in @(Get-PnpDevice -Class AudioEndpoint -ErrorAction Stop)) {
  if($dev.InstanceId -match '(?i)^SWD\\MMDEVAPI\\\{0\.0\.([01])\.00000000\}\.(\{[a-f0-9-]{36}\})$') {
   $type=if($Matches[1] -eq '1'){'Capture'}else{'Render'}
   $guid=$Matches[2].ToUpperInvariant()
   $reg="HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\MMDevices\Audio\$type\$guid\FxProperties"
   $fx=$null
   try {$fx=Get-ItemPropertyValue -LiteralPath $reg -Name $fxValue -ErrorAction Stop} catch {}
   [pscustomobject]@{Name=$dev.FriendlyName;Direction=$type;Status=$dev.Status;InstanceId=$dev.InstanceId;Guid=$guid;FxPath=$reg;Effect=$fx}
  }
 }
}
function Select-Endpoint {
 if (!$EndpointId) {throw 'Provide -EndpointId from -Action List.'}
 $items=@(Get-Endpoints | Where-Object {$_.InstanceId -ieq $EndpointId})
 if($items.Count -ne 1){throw 'Endpoint not found.'}
 if($items[0].Direction -ne $Direction){throw 'Endpoint direction mismatch.'}
 if(!(Test-Path -LiteralPath $items[0].FxPath)){throw 'Endpoint has no FxProperties key.'}
 return $items[0]
}
function Get-State {
 if(!(Test-Path -LiteralPath $statePath)){return @()}
 $data=Get-Content -LiteralPath $statePath -Raw -Encoding UTF8
 if(!$data){return @()}
 return @(ConvertFrom-Json -InputObject $data)
}
function Set-State($items){
 New-Item -ItemType Directory -Path $stateDir -Force | Out-Null
 $temp="$statePath.tmp"
 [IO.File]::WriteAllText($temp,(ConvertTo-Json -InputObject @($items) -Depth 4),[Text.UTF8Encoding]::new($false))
 Move-Item -LiteralPath $temp -Destination $statePath -Force
}
if($Action -eq 'List'){
 Get-Endpoints | Select-Object Name,Direction,Status,InstanceId,Effect | Format-List
 return
}
if($Action -eq 'Status'){
 Write-Host "DLL installed: $(Test-Path -LiteralPath $installedDll)"
 Write-Host "COM registered: $(Test-Path -LiteralPath ('HKLM:\SOFTWARE\Classes\CLSID\'+$clsids.Capture))"
 @(Get-State) | Format-Table -AutoSize
 return
}
if(!(Is-Admin)){throw 'Run an elevated PowerShell window as Administrator. No changes made.'}
if($Action -eq 'SetGain'){
 $key='HKLM:\SOFTWARE\AuralWeaveAPO'
 if($PSCmdlet.ShouldProcess($key,"Set $Direction gain to $GainPercent percent")){
  New-Item -Path $key -Force | Out-Null
  New-ItemProperty -Path $key -Name ($Direction+'GainPercent') -PropertyType DWord -Value $GainPercent -Force | Out-Null
  Write-Host 'New audio streams pick up the new gain; close/reopen the client.'
 }
 return
}
$endpoint=Select-Endpoint
$all=@(Get-State | Where-Object {$_})
$matches=@($all | Where-Object {$_.InstanceId -ieq $endpoint.InstanceId})
$clsid=$clsids[$Direction]
if($Action -eq 'Install'){
 if(!$ExperimentalEndpointOverride){throw 'Explicit -ExperimentalEndpointOverride is required. Endpoint registry override is not a supported Microsoft deployment.'}
 if(!(Test-Path -LiteralPath $DllPath)){throw "Build DLL first: $DllPath"}
 $signature=Get-AuthenticodeSignature -LiteralPath $DllPath
 if($signature.Status -ne 'Valid'){
  if(!$AllowUnsigned){throw 'Unsigned DLL. Supply a trusted signed DLL or explicitly use -AllowUnsigned for local experimentation.'}
  Write-Warning 'Unsigned APO may be rejected by Protected Audio. Windows security settings will NOT be disabled.'
 }
 if($endpoint.Effect -and $endpoint.Effect -ine $clsid){throw "Existing vendor EFX $($endpoint.Effect); refusing to replace it."}
 if($matches.Count){throw 'Endpoint already recorded; uninstall first.'}
 if(!$PSCmdlet.ShouldProcess($endpoint.Name,'Register COM DLL and attach experimental endpoint EFX')){return}
 New-Item -ItemType Directory -Path $stateDir -Force | Out-Null
 $backup=Join-Path $stateDir ("backup-$($Direction.ToLowerInvariant())-$($endpoint.Guid.Trim('{}')).reg")
 $regExePath=$endpoint.FxPath.Replace('HKLM:','HKEY_LOCAL_MACHINE')
 & reg.exe export $regExePath $backup /y | Out-Null
 if($LASTEXITCODE -ne 0 -or !(Test-Path $backup)){throw 'FxProperties backup failed; no endpoint change.'}
 try{
  New-Item -ItemType Directory -Path $installDir -Force | Out-Null
  if(Test-Path -LiteralPath $installedDll){
   if((Get-FileHash $installedDll).Hash -ne (Get-FileHash $DllPath).Hash){throw 'Installed DLL is different. Uninstall endpoints before upgrading.'}
  }else{Copy-Item -LiteralPath $DllPath -Destination $installedDll -ErrorAction Stop}
  & "$env:windir\System32\regsvr32.exe" /s $installedDll
  if($LASTEXITCODE -ne 0){throw "COM registration failed: $LASTEXITCODE"}
  New-ItemProperty -LiteralPath $endpoint.FxPath -Name $fxValue -PropertyType String -Value $clsid -Force -ErrorAction Stop | Out-Null
  $all += [pscustomobject]@{InstanceId=$endpoint.InstanceId;Direction=$Direction;Guid=$endpoint.Guid;Backup=$backup;Clsid=$clsid}
  Set-State $all
  Write-Warning 'Experimental EFX attached. Close/reopen apps or reboot to try it. Success in reg.exe is not proof that Windows loaded the APO.'
 }catch{
  if(!$endpoint.Effect){
   try{Remove-ItemProperty -LiteralPath $endpoint.FxPath -Name $fxValue -ErrorAction SilentlyContinue}catch{}
  }
  if($endpoint.Effect){
   try{New-ItemProperty -LiteralPath $endpoint.FxPath -Name $fxValue -PropertyType String -Value $endpoint.Effect -Force | Out-Null}catch{}
  }
  throw
 }
 return
}
if($Action -eq 'Uninstall'){
 if($matches.Count -ne 1){throw 'No installation record for this endpoint.'}
 if($endpoint.Effect -ine $clsid){throw 'Endpoint EFX was changed externally. Refusing to touch it.'}
 if(!$PSCmdlet.ShouldProcess($endpoint.Name,'Detach our EFX; unregister DLL if last endpoint')){return}
 Remove-ItemProperty -LiteralPath $endpoint.FxPath -Name $fxValue -ErrorAction Stop
 $left=@($all | Where-Object {$_.InstanceId -ine $endpoint.InstanceId})
 Set-State $left
 if($left.Count -eq 0 -and (Test-Path $installedDll)){
  & "$env:windir\System32\regsvr32.exe" /u /s $installedDll
  if($LASTEXITCODE -ne 0){Write-Warning 'COM unregister failed; DLL left in place.'}
  else{try{Remove-Item -LiteralPath $installedDll -ErrorAction Stop}catch{Write-Warning 'DLL is locked by Windows; remove after reboot.'}}
 }
 Write-Host 'Our EFX detached; other device effects were not overwritten.'
}
