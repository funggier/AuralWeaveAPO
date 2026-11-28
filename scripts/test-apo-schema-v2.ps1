#Requires -Version 5.1
<#
.SYNOPSIS
  Validate the schema-v2 per-endpoint graph through the actual APO COM DLL.
.DESCRIPTION
  Uses an explicitly selected, free Windows capture endpoint (CABLE Output
  recommended). Creates a temporary *AuralWeaveAPO-only* preferences key.
  The COM smoke-test creates synthetic sound, never opens a WASAPI stream.
  It never changes MMDevice FxProperties, system audio services, or driver
  registrations. Test key is deleted in a finally block.
#>
[CmdletBinding()]
param([Parameter(Mandatory=$true)][string]$EndpointId)
$ErrorActionPreference='Stop'
$repo=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$exe=Join-Path $repo 'build\apo\AuralWeaveAPOEndpointToggleTests.exe'
$parent='HKLM:\SOFTWARE\AuralWeaveAPO\Endpoints'
$identity=[Security.Principal.WindowsIdentity]::GetCurrent()
if(!([Security.Principal.WindowsPrincipal]$identity).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator)){
    throw 'Administrator privileges required for a temporary test registry key.'
}
if(!(Test-Path -LiteralPath $exe)){throw 'Build the APO before testing.'}
$manager=Join-Path $repo 'scripts\manage-apo.ps1'
$all=(& $manager -Action List -AsJson | ConvertFrom-Json)
$selected=@($all|Where-Object{
    $_.Direction -eq 'Capture' -and $_.InstanceId -ieq $EndpointId -and $_.Status -eq 'OK'
})
if($selected.Count -ne 1){throw 'The selected capture device is not an active Windows MMDevice.'}
if($EndpointId -notmatch '(?i)\.(\{[a-f0-9-]{36}\})$'){throw 'Malformed MMDevice endpoint GUID.'}
$guid=([Guid]$Matches[1]).ToString('B').ToUpperInvariant()
$path=Join-Path $parent $guid
if(Test-Path -LiteralPath $path){
    throw 'This endpoint has existing AuralWeaveAPO preferences. Refusing to overwrite them.'
}
$source=Join-Path $repo 'build\apo\AuralWeaveAPO.dll'
$installed='C:\Program Files\AuralWeaveAPO\AuralWeaveAPO.dll'
if(!(Test-Path $installed) -or
  (Get-FileHash $installed).Hash -ne (Get-FileHash $source).Hash){
    throw 'Installed registered APO DLL differs from current graph build.'
}
$created=$false
try {
    New-Item -Path $path -ItemType RegistryKey -ErrorAction Stop | Out-Null
    $created=$true
    $key=[Microsoft.Win32.Registry]::LocalMachine.OpenSubKey(
        ('SOFTWARE\AuralWeaveAPO\Endpoints\'+$guid),$true)
    if(!$key){throw 'Unable to open temporary endpoint test key for writing.'}
    $key.SetValue('EndpointId',$EndpointId,[Microsoft.Win32.RegistryValueKind]::String)
    $key.SetValue('Enabled',0,[Microsoft.Win32.RegistryValueKind]::DWord)
    $key.SetValue('StageSchemaVersion',0,[Microsoft.Win32.RegistryValueKind]::DWord)
    $key.SetValue('StageCount',2,[Microsoft.Win32.RegistryValueKind]::DWord)
    $key.SetValue('Stage0Kind',0,[Microsoft.Win32.RegistryValueKind]::DWord)
    $key.SetValue('Stage0Enabled',1,[Microsoft.Win32.RegistryValueKind]::DWord)
    $key.SetValue('Stage0GainPercent',150,[Microsoft.Win32.RegistryValueKind]::DWord)
    $key.SetValue('Stage1Kind',0,[Microsoft.Win32.RegistryValueKind]::DWord)
    $key.SetValue('Stage1Enabled',1,[Microsoft.Win32.RegistryValueKind]::DWord)
    $key.SetValue('Stage1GainPercent',200,[Microsoft.Win32.RegistryValueKind]::DWord)
    $key.SetValue('StageSchemaVersion',2,[Microsoft.Win32.RegistryValueKind]::DWord)
    $key.SetValue('Enabled',1,[Microsoft.Win32.RegistryValueKind]::DWord)

    & $exe $EndpointId 3.0
    if($LASTEXITCODE -ne 0){throw 'V2 duplicate Gain processing failed.'}
    $key.SetValue('Stage1Enabled',0,[Microsoft.Win32.RegistryValueKind]::DWord)
    & $exe $EndpointId 1.5
    if($LASTEXITCODE -ne 0){throw 'V2 stage bypass failed.'}
    $key.SetValue('Enabled',0,[Microsoft.Win32.RegistryValueKind]::DWord)
    & $exe $EndpointId 1.0
    if($LASTEXITCODE -ne 0){throw 'V2 endpoint bypass failed.'}
    Write-Host 'PASS: Native APO COM reads endpoint-specific schema-v2; duplicated stages, stage bypass and endpoint bypass.'
}finally {
    if($created) {
        if($key){$key.Dispose();$key=$null}
        $current=Get-Item -LiteralPath $path -ErrorAction SilentlyContinue
        if($current -and (
            [string]$current.GetValue('EndpointId','') -ieq $EndpointId -or
            ($current.GetValueNames().Count -eq 0 -and
             $current.GetSubKeyNames().Count -eq 0))) {
            Remove-Item -LiteralPath $path -Recurse -Force -ErrorAction Stop
            Write-Host 'PASS: Temporary AuralWeaveAPO-only preferences deleted.'
        }else{
            Write-Warning 'Temporary test key changed ownership; left in place for inspection.'
        }
    }
}