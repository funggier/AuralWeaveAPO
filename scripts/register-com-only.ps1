#Requires -Version 5.1
<#
.SYNOPSIS
  Registers the AuralWeaveAPO user-mode DLL, WITHOUT associating any endpoint.
.DESCRIPTION
  For controlled lab testing of COM activation only. Registry registration
  DOES NOT make Discord or other applications use this APO. No INF, driver,
  audio endpoint FxProperties, or Windows protected audio settings are touched.
  Safe removal: -Action Unregister.
#>
[CmdletBinding(SupportsShouldProcess=$true,ConfirmImpact='High')]
param(
    [ValidateSet('Status','Register','Unregister')][string]$Action='Status',
    [string]$DllPath,
    [switch]$AsJson
)
$ErrorActionPreference='Stop'
$repo=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
if(!$DllPath){$DllPath=Join-Path $repo 'build\apo\AuralWeaveAPO.dll'}
$installedRoot=Join-Path $env:ProgramFiles 'AuralWeaveAPO'
$installedDll=Join-Path $installedRoot 'AuralWeaveAPO.dll'
$stateRoot=Join-Path $env:ProgramData 'AuralWeaveAPO'
$stateFile=Join-Path $stateRoot 'com-only.json'
$clsids=@(
  '{E47AA197-5291-473D-985C-9221E4AA6381}',
  '{4D805E1C-63A6-4E5C-A736-FAB66F339491}'
)
function Is-Administrator {
    $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
    return ([Security.Principal.WindowsPrincipal]$identity).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)
}
function Read-ComPath([string]$clsid) {
    $key='HKLM:\SOFTWARE\Classes\CLSID\'+$clsid+'\InprocServer32'
    if(!(Test-Path -LiteralPath $key)){return $null}
    return [string](Get-Item -LiteralPath $key -ErrorAction Stop).GetValue('')
}
function Invoke-Registration([string]$dll,[bool]$unregister) {
    $exe=Join-Path $env:windir 'System32\regsvr32.exe'
    if(!(Test-Path -LiteralPath $exe)){throw 'System regsvr32.exe missing'}
    $argsList=if($unregister){@('/u','/s',('"' + $dll + '"'))}
              else{@('/s',('"' + $dll + '"'))}
    # GUI-subsystem regsvr32 may return before finishing when invoked bare.
    $process=Start-Process -FilePath $exe -ArgumentList $argsList -Wait -PassThru -WindowStyle Hidden -ErrorAction Stop
    return [int]$process.ExitCode
}

function Inspect {
    $paths=@($clsids | ForEach-Object { Read-ComPath $_ })
    $apokeys=@($clsids | ForEach-Object {
        Test-Path -LiteralPath ('HKLM:\SOFTWARE\Classes\AudioEngine\AudioProcessingObjects\'+$_)
    })
    $state=$null
    if(Test-Path -LiteralPath $stateFile){
        $state=Get-Content -LiteralPath $stateFile -Raw -Encoding UTF8 | ConvertFrom-Json
    }
    return [pscustomobject]@{
        Elevated=(Is-Administrator)
        InstalledDll=(Test-Path -LiteralPath $installedDll)
        CaptureComPath=$paths[0]
        RenderComPath=$paths[1]
        CaptureApoRegistered=$apokeys[0]
        RenderApoRegistered=$apokeys[1]
        ManagementStatePresent=($null -ne $state)
        ManagementInstalledHash=if($state){$state.Sha256}else{$null}
        AudioEndpointAssociation='NOT_CONFIGURED'
        AudioEngineActivation='NOT_VERIFIED'
    }
}
function Throw-IfOwnedByOther {
    foreach($clsid in $clsids){
        $path=Read-ComPath $clsid
        if($path -and ![string]::Equals($path,$installedDll,[StringComparison]::OrdinalIgnoreCase)){
            throw "COM CLSID $clsid is registered to a different DLL: $path. Refusing to overwrite it."
        }
    }
}
$before=Inspect
if($Action -eq 'Status'){
    if($AsJson){$before|ConvertTo-Json -Depth 6}
    else{$before|Format-List}
    return
}
if(!(Is-Administrator)){throw 'Administrator privileges required. No changes made.'}
if($Action -eq 'Register'){
    if(!(Test-Path -LiteralPath $DllPath)){throw 'Build the APO before registering it.'}
    if($before.InstalledDll -or $before.CaptureComPath -or $before.RenderComPath -or $before.ManagementStatePresent) {
        throw 'Already registered or partly installed. Inspect Status; do not silently overwrite.'
    }
    if(!$PSCmdlet.ShouldProcess($installedDll,'Stage DLL and register two COM APO classes only (NO endpoint association)')){return}
    $sourceHash=(Get-FileHash -LiteralPath $DllPath -Algorithm SHA256).Hash
    try {
        New-Item -ItemType Directory -Path $installedRoot -Force | Out-Null
        Copy-Item -LiteralPath $DllPath -Destination $installedDll -ErrorAction Stop
        if((Get-FileHash -LiteralPath $installedDll -Algorithm SHA256).Hash -ne $sourceHash){
            throw 'Staged DLL failed hash verification.'
        }
        $exit=Invoke-Registration $installedDll $false
        if($exit -ne 0){throw "regsvr32 registration failed with code $exit"}
        $after=Inspect
        if(![string]::Equals($after.CaptureComPath,$installedDll,[StringComparison]::OrdinalIgnoreCase) -or
           ![string]::Equals($after.RenderComPath,$installedDll,[StringComparison]::OrdinalIgnoreCase) -or
           !$after.CaptureApoRegistered -or !$after.RenderApoRegistered){
            throw 'COM registration missing or does not point to the staged DLL.'
        }
        New-Item -ItemType Directory -Path $stateRoot -Force | Out-Null
        $record=[ordered]@{
            InstallType='COM_ONLY_NO_ENDPOINT'
            InstalledPath=$installedDll
            Sha256=$sourceHash
            RepoCommit=((& git -C $repo rev-parse HEAD) -join '')
            NoAudioEndpointChanges=$true
        }
        [IO.File]::WriteAllText($stateFile,(ConvertTo-Json $record -Depth 4),
                                [Text.UTF8Encoding]::new($false))
        Write-Host 'PASS: COM-only registration finished. No capture/render endpoint associated.'
        $after=Inspect
        if($AsJson){$after|ConvertTo-Json -Depth 6}else{$after|Format-List}
    }catch{
        $message=$_.Exception.Message
        try {
            $a=Inspect
            if($a.CaptureComPath -or $a.RenderComPath -or
               $a.CaptureApoRegistered -or $a.RenderApoRegistered){
                $rollbackCode=Invoke-Registration $installedDll $true
                if($rollbackCode -ne 0){
                    throw "COM-only rollback unregistration failed with code $rollbackCode"
                }
            }
            $post=Inspect
            if($post.CaptureComPath -or $post.RenderComPath -or
               $post.CaptureApoRegistered -or $post.RenderApoRegistered){
                throw 'Some COM/APO keys remain after rollback'
            }
            if(Test-Path -LiteralPath $stateFile){Remove-Item -LiteralPath $stateFile -Force}
            if(Test-Path -LiteralPath $installedDll){Remove-Item -LiteralPath $installedDll -Force}
        }catch{
            Write-Warning "Rollback incomplete. DLL preserved if possible: $($_.Exception.Message)"
        }
        throw "COM-only registration failed: $message"
    }
    return
}
if($Action -eq 'Unregister'){
    Throw-IfOwnedByOther
    if(!(Test-Path -LiteralPath $stateFile)){throw 'No COM-only ownership record. Refusing to unregister unknown registration.'}
    $record=Get-Content -LiteralPath $stateFile -Raw -Encoding UTF8 | ConvertFrom-Json
    if($record.InstallType -ne 'COM_ONLY_NO_ENDPOINT' -or
       $record.InstalledPath -ine $installedDll){throw 'Registration ownership mismatch.'}
    if(!(Test-Path -LiteralPath $installedDll)){throw 'Staged DLL missing: manual recovery required.'}
    if((Get-FileHash -LiteralPath $installedDll -Algorithm SHA256).Hash -ne $record.Sha256){
        throw 'Installed DLL hash differs from owned record. Refusing to uninstall unrelated DLL.'
    }
    $endpointState=Join-Path $stateRoot 'endpoints.json'
    if(Test-Path -LiteralPath $endpointState){
        $endpoints=@(Get-Content -LiteralPath $endpointState -Raw -Encoding UTF8 | ConvertFrom-Json)
        if($endpoints.Count -gt 0){throw 'An APO endpoint is associated; detach it first.'}
    }
    if(!$PSCmdlet.ShouldProcess($installedDll,'Unregister only these two COM APO classes and remove staged DLL')){return}
    $exit=Invoke-Registration $installedDll $true
    if($exit -ne 0){throw "COM unregistration failed with code $exit"}
    $after=Inspect
    if($after.CaptureComPath -or $after.RenderComPath -or
       $after.CaptureApoRegistered -or $after.RenderApoRegistered){
        throw 'COM keys remain registered; preserving DLL and state for manual recovery.'
    }
    Remove-Item -LiteralPath $stateFile -Force
    try {Remove-Item -LiteralPath $installedDll -Force -ErrorAction Stop}
    catch {Write-Warning "Unregistered COM, DLL is still in use: $($_.Exception.Message)"}
    Write-Host 'PASS: COM-only classes unregistered; audio endpoints untouched.'
    if($AsJson){(Inspect)|ConvertTo-Json -Depth 6}
    else{(Inspect)|Format-List}
}