#Requires -Version 5.1
[CmdletBinding(SupportsShouldProcess=$true,ConfirmImpact='High')]
param(
    [ValidateSet('Status','Install','Uninstall')][string]$Action='Status',
    [switch]$AsJson
)
$ErrorActionPreference='Stop'
$repo=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$destination=Join-Path $env:ProgramFiles 'AuralWeaveAPO\Settings'
$managerDir=Join-Path $destination 'scripts'
$launcher=Join-Path $destination 'AuralWeaveAPO-Settings.cmd'
$stateDir=Join-Path $env:ProgramData 'AuralWeaveAPO'
$stateFile=Join-Path $stateDir 'settings-ui.json'
$shortcut=Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\AuralWeaveAPO Settings.lnk'
$files=@(
 'AuralWeaveAPO-Settings.cmd',
 'scripts\AuralWeaveAPO-Settings.ps1',
 'scripts\manage-apo.ps1'
)
function Is-Elevated {
 $who=[Security.Principal.WindowsIdentity]::GetCurrent()
 return ([Security.Principal.WindowsPrincipal]$who).IsInRole(
   [Security.Principal.WindowsBuiltInRole]::Administrator)
}
function Load-State {
 if(!(Test-Path -LiteralPath $stateFile)){return $null}
 return Get-Content -LiteralPath $stateFile -Raw -Encoding UTF8 | ConvertFrom-Json
}
function Inspect {
 $state=Load-State
 $installed=(Test-Path -LiteralPath $launcher) -and
            (Test-Path -LiteralPath (Join-Path $managerDir 'AuralWeaveAPO-Settings.ps1'))
 return [pscustomobject]@{
  Elevated=Is-Elevated
  SettingsInstalled=[bool]$installed
  SettingsPath=$destination
  StartMenuShortcutPresent=(Test-Path -LiteralPath $shortcut)
  StateRecordPresent=($null -ne $state)
  DeviceAudioEngineAssociation='NOT_CONFIGURED'
  Note='Separate settings window; does NOT modify Windows Line In Properties Advanced tab or vendor effects.'
 }
}
if($Action -eq 'Status'){
 $result=Inspect
 if($AsJson){$result|ConvertTo-Json -Depth 4}else{$result|Format-List}
 return
}
if(!(Is-Elevated)){throw 'Run this installer in elevated PowerShell.'}
if($Action -eq 'Install'){
 if(Load-State){throw 'Settings UI is already managed. Uninstall before reinstalling.'}
 if((Test-Path $destination) -and (Get-ChildItem $destination -Force|Select-Object -First 1)){
    throw 'Existing Settings directory is not recorded as ours; refusing to overwrite.'
 }
 foreach($name in $files){if(!(Test-Path -LiteralPath (Join-Path $repo $name))){throw "Missing $name"}}
 if(!$PSCmdlet.ShouldProcess($destination,'Install separate AuralWeaveAPO Settings window and Start Menu link')){return}
 try{
  foreach($name in $files){
   $src=Join-Path $repo $name
   $dst=Join-Path $destination $name
   New-Item -ItemType Directory -Path (Split-Path $dst -Parent) -Force|Out-Null
   Copy-Item -LiteralPath $src -Destination $dst -Force -ErrorAction Stop
  }
  $shell=New-Object -ComObject WScript.Shell
  $link=$shell.CreateShortcut($shortcut)
  $link.TargetPath=Join-Path $env:windir 'System32\WindowsPowerShell\v1.0\powershell.exe'
  $uiScript=Join-Path $managerDir 'AuralWeaveAPO-Settings.ps1'
  $link.Arguments='-NoProfile -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File "'+$uiScript+'"'
  $link.WorkingDirectory=$destination
  $link.Description='Configure per-device Enable AuralWeaveAPO preference'
  $link.Save()
  New-Item -ItemType Directory -Path $stateDir -Force|Out-Null
  $manifest=[ordered]@{Type='SETTINGS_UI_ONLY';Directory=$destination;Shortcut=$shortcut;
   FileHashes=@($files|ForEach-Object{[ordered]@{RelativePath=$_;SHA256=(Get-FileHash (Join-Path $destination $_) -Algorithm SHA256).Hash}})}
  [IO.File]::WriteAllText($stateFile,(ConvertTo-Json $manifest -Depth 7),[Text.UTF8Encoding]::new($false))
  Write-Host 'PASS: Settings UI installed with Windows Start Menu entry.'
 }catch{
  if(Test-Path -LiteralPath $shortcut){Remove-Item -LiteralPath $shortcut -Force -ErrorAction SilentlyContinue}
  if(Test-Path -LiteralPath $destination){Remove-Item -LiteralPath $destination -Recurse -Force -ErrorAction SilentlyContinue}
  throw
 }
 return
}
if($Action -eq 'Uninstall'){
 $state=Load-State
 if(!$state -or $state.Type -ne 'SETTINGS_UI_ONLY' -or $state.Directory -ine $destination){
  throw 'Settings UI installation is not owned by this program.'
 }
 foreach($entry in $state.FileHashes){
  $full=Join-Path $destination $entry.RelativePath
  if(!(Test-Path -LiteralPath $full) -or
     (Get-FileHash -LiteralPath $full -Algorithm SHA256).Hash -ne $entry.SHA256){
     throw "A managed file changed: $($entry.RelativePath); refusing to remove unknown files."
  }
 }
 if((Test-Path -LiteralPath $shortcut)){
  $shell=New-Object -ComObject WScript.Shell
  $current=$shell.CreateShortcut($shortcut)
  $newUi=$current.Arguments -like '*AuralWeaveAPO-Settings.ps1*' -and
         $current.TargetPath -like '*WindowsPowerShell*v1.0*powershell.exe'
  $oldUi=$current.Arguments -like '*AuralWeaveAPO-Settings.cmd*' -and
         $current.TargetPath -like '*cmd.exe'
  if(!$newUi -and !$oldUi){
    throw 'Start Menu shortcut was changed by another application; refusing removal.'
  }
 }
 if(!$PSCmdlet.ShouldProcess($destination,'Remove Settings UI only (preserve APO DLL and audio configuration)')){return}
 if(Test-Path -LiteralPath $shortcut){Remove-Item -LiteralPath $shortcut -Force}
 Remove-Item -LiteralPath $destination -Recurse -Force -ErrorAction Stop
 Remove-Item -LiteralPath $stateFile -Force -ErrorAction Stop
 Write-Host 'PASS: separate Settings UI removed; APO DLL and Windows audio device properties untouched.'
}