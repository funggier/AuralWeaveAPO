#Requires -Version 5.1
<#
.SYNOPSIS
  Preserve all installed Realtek Line In extension packages, driver and APO.
.DESCRIPTION
  Uses pnputil /export-driver and reg export ONLY. No live driver change,
  audio service restart, registry import, driver install, or COM replacement.
#>
[CmdletBinding()]
param([switch]$AsJson)
$ErrorActionPreference='Stop'
$repo=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$os=Get-CimInstance Win32_OperatingSystem
if($os.BuildNumber -ne '19045'){throw 'Only the inspected Windows 10 build 19045 is eligible'}
$id=[Security.Principal.WindowsIdentity]::GetCurrent()
if(!([Security.Principal.WindowsPrincipal]$id).IsInRole(
 [Security.Principal.WindowsBuiltInRole]::Administrator)){throw 'Run elevated'}
$gate=(& (Join-Path $PSScriptRoot 'audit-win10-apo-deployment.ps1') -AsJson)|ConvertFrom-Json
$topo=(& (Join-Path $PSScriptRoot 'audit-realtek-topology-sfx.ps1') -AsJson)|ConvertFrom-Json
if(!$gate.Realtek.VendorEfxUnchanged -or !$topo.SafeToBuildOfflineCandidate){
  throw 'Realtek original FX mismatched before snapshot'
}
$stamp=(Get-Date).ToString('yyyyMMdd-HHmmss')
$target=Join-Path $repo ('build\driver\realtek-activation-backup\'+$stamp)
New-Item -ItemType Directory -Path $target -Force|Out-Null
$pnp=Join-Path $env:windir 'System32\pnputil.exe'
$packages=@('oem12.inf','oem26.inf','oem42.inf','oem43.inf')
$results=@()
foreach($pkg in $packages) {
  $dir=Join-Path $target ($pkg -replace '\.inf$','')
  New-Item -Path $dir -ItemType Directory -Force | Out-Null
  $output=@(& $pnp /export-driver $pkg $dir 2>&1 | ForEach-Object{"$_"})
  $exit=$LASTEXITCODE
  if($exit -ne 0 -or @(Get-ChildItem -LiteralPath $dir -Recurse -File).Count -eq 0){
    throw ('Export OEM package '+$pkg+' failed: '+($output -join ' | '))
  }
  $files=@(Get-ChildItem -LiteralPath $dir -Recurse -File | ForEach-Object{
     [pscustomobject]@{RelativePath=$_.FullName.Substring($dir.Length+1);
       SHA256=(Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash}
  })
  $results += [pscustomobject]@{PublishedName=$pkg;Files=$files}
}
$reg=Join-Path $env:windir 'System32\reg.exe'
$fxKey='HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\MMDevices\Audio\Capture\{D0A27F27-8F54-4DA7-9CBB-B30667915E18}\FxProperties'
$ksPath=$topo.KsTopologyFxPath.Replace('Microsoft.PowerShell.Core\Registry::HKEY_LOCAL_MACHINE\','HKLM\')
$keys=@(
  @{Name='linein-original-fxproperties';Key=$fxKey},
  @{Name='ks-topo-original-FX0';Key=$ksPath}
)
$exports=@()
foreach($k in $keys){
  $file=Join-Path $target ($k.Name+'.reg')
  $output=@(& $reg export $k.Key $file /y 2>&1 |ForEach-Object{"$_"})
  if($LASTEXITCODE -ne 0 -or !(Test-Path -LiteralPath $file)){
    throw ('Registry export failed for '+$k.Name+': '+($output -join ' | '))
  }
  $exports += [pscustomobject]@{Path=$file;RegistryKey=$k.Key;
      SHA256=(Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash}
}
$manifest=[pscustomobject][ordered]@{
  Created=(Get-Date).ToString('o')
  MachineOS='Windows 10 22H2, build 19045'
  RealtekHardware='HDAUDIO\FUNC_01&VEN_10EC&DEV_0897&SUBSYS_18491897'
  OriginalVendorEfx='{AB3B404A-B18F-4b4f-B91F-77F2DE95EB18}'
  OriginalDriverPkgs=$results
  OriginalRegistryExports=$exports
  AudioDgPidsBefore=@($gate.AudiodgPids)
  NoOEMDriverChanged=$true
  NoRegistryImported=$true
  NoAudioRestart=$true
  LiveBindingRollbackVerified=$false
  Note='Snapshot evidence only; restoring these files is NOT an automatic safe rollback.'
}
[IO.File]::WriteAllText((Join-Path $target 'manifest.json'),($manifest|ConvertTo-Json -Depth 9),
 [Text.UTF8Encoding]::new($false))
if($AsJson){$manifest|ConvertTo-Json -Depth 9}else{$manifest|Format-List}
