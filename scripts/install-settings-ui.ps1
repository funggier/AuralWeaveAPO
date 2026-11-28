#Requires -Version 5.1
[CmdletBinding(SupportsShouldProcess=$true,ConfirmImpact='High')]
param([ValidateSet('Status','Install','Uninstall')][string]$Action='Status',[switch]$AsJson)
$ErrorActionPreference='Stop'
$root=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$source=Join-Path $root 'build\desktop'
$destination=Join-Path $env:ProgramFiles 'AuralWeaveAPO\Settings'
$installedExe=Join-Path $destination 'AuralWeaveAPO.exe'
$stateDir=Join-Path $env:ProgramData 'AuralWeaveAPO'
$statePath=Join-Path $stateDir 'settings-ui.json'
$shortcut=Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\AuralWeaveAPO Settings.lnk'
function Admin {
 $current=[Security.Principal.WindowsIdentity]::GetCurrent()
 return ([Security.Principal.WindowsPrincipal]$current).IsInRole(
  [Security.Principal.WindowsBuiltInRole]::Administrator)
}
function State {
 if(!(Test-Path -LiteralPath $statePath)){return $null}
 return Get-Content -LiteralPath $statePath -Raw -Encoding UTF8|ConvertFrom-Json
}
function Inspection {
 [pscustomobject]@{
  Elevated=Admin
  WpfSettingsInstalled=(Test-Path -LiteralPath $installedExe)
  InstalledPath=$installedExe
  StartMenuShortcutPresent=(Test-Path -LiteralPath $shortcut)
  InstallationOwned=((State).Type -eq 'WPF_APO_SETTINGS')
  EndpointAssociation='NOT_CONFIGURED_OR_VERIFIED'
  Note='Reuses the original AuralWeave WPF theme; original devices and drivers unchanged'
 }
}
if($Action -eq 'Status'){
 $value=Inspection
 if($AsJson){$value|ConvertTo-Json -Depth 5}else{$value|Format-List}
 return
}
if(!(Admin)){throw 'Administrator permission required to install/remove the settings application.'}
if($Action -eq 'Install'){
 if(!(Test-Path -LiteralPath (Join-Path $source 'AuralWeaveAPO.exe'))){
  throw 'Run scripts\build-apo-ui.ps1 first to create the WPF application.'
 }
 if(State){throw 'Settings UI installation already exists. Uninstall the managed version first.'}
 if(Test-Path -LiteralPath $destination){
  $unknown=@(Get-ChildItem -LiteralPath $destination -Force |
   Where-Object {$_.Name -notin @('presets','settings')})
  if($unknown.Count){throw 'Destination contains files not owned by this installer.'}
 }
 $sourceFiles=@(Get-ChildItem -LiteralPath $source -File -Recurse)
 if(!$sourceFiles.Count){throw 'No desktop build output found.'}
 if(!$PSCmdlet.ShouldProcess($destination,'Install AuralWeaveAPO WPF UI and Start Menu shortcut')){return}
 $copied=@()
 try{
  foreach($item in $sourceFiles){
   $relative=$item.FullName.Substring($source.Length).TrimStart('\')
   $dst=Join-Path $destination $relative
   New-Item -ItemType Directory -Path (Split-Path $dst -Parent) -Force|Out-Null
   if(Test-Path -LiteralPath $dst){throw "Unexpected existing file: $dst"}
   Copy-Item -LiteralPath $item.FullName -Destination $dst -ErrorAction Stop
   $copied+=[pscustomobject]@{Path=$relative;Sha256=(Get-FileHash -LiteralPath $dst -Algorithm SHA256).Hash}
  }
  $shell=New-Object -ComObject WScript.Shell
  $link=$shell.CreateShortcut($shortcut)
  $link.TargetPath=$installedExe
  $link.WorkingDirectory=$destination
  $link.Description='Manage Windows Audio Endpoint APO settings and per-device filters'
  $link.Save()
  New-Item -ItemType Directory -Path $stateDir -Force|Out-Null
  $record=[ordered]@{Type='WPF_APO_SETTINGS';Path=$destination;Shortcut=$shortcut;Files=$copied}
  [IO.File]::WriteAllText($statePath,(ConvertTo-Json $record -Depth 8),
   [Text.UTF8Encoding]::new($false))
  Write-Host "Installed AuralWeaveAPO WPF Settings: $installedExe"
  Write-Host 'All endpoint/driver/audio-engine settings unchanged.'
 }catch{
  if(Test-Path -LiteralPath $shortcut){Remove-Item -LiteralPath $shortcut -Force -ErrorAction SilentlyContinue}
  foreach($item in $copied){
   Remove-Item -LiteralPath (Join-Path $destination $item.Path) -Force -ErrorAction SilentlyContinue
  }
  throw
 }
 return
}
if($Action -eq 'Uninstall'){
 $record=State
 if(!$record -or $record.Type -ne 'WPF_APO_SETTINGS' -or
     $record.Path -ine $destination){throw 'UI not owned by this installer.'}
 foreach($item in $record.Files){
  $file=Join-Path $destination $item.Path
  if(!(Test-Path -LiteralPath $file) -or
     (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -ne $item.Sha256){
   throw "Managed binary changed; refusing deletion: $file"
  }
 }
 if(Test-Path -LiteralPath $shortcut){
  $shell=New-Object -ComObject WScript.Shell
  $current=$shell.CreateShortcut($shortcut)
  if($current.TargetPath -ine $installedExe){throw 'Start Menu shortcut target changed.'}
 }
 if(!$PSCmdlet.ShouldProcess($destination,'Uninstall WPF settings binaries only; preserve presets and audio registry')){return}
 if(Test-Path -LiteralPath $shortcut){Remove-Item -LiteralPath $shortcut -Force}
 foreach($item in $record.Files){
  Remove-Item -LiteralPath (Join-Path $destination $item.Path) -Force -ErrorAction Stop
 }
 $dirs=@(Get-ChildItem -LiteralPath $destination -Directory -Recurse -ErrorAction SilentlyContinue |
  Sort-Object FullName -Descending)
 foreach($dir in $dirs){if(!(Get-ChildItem -LiteralPath $dir.FullName -Force | Select-Object -First 1)){
   Remove-Item -LiteralPath $dir.FullName -Force
 }}
 if(Test-Path $destination){if(!(Get-ChildItem $destination -Force|Select-Object -First 1)){
  Remove-Item -LiteralPath $destination -Force
 }}
 Remove-Item -LiteralPath $statePath -Force
 Write-Host 'Uninstalled AuralWeaveAPO WPF Settings. Per-endpoint settings, Filter presets and APO COM DLL preserved.'
}
