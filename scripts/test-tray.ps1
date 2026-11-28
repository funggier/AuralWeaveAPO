#Requires -Version 5.1
<#
.SYNOPSIS
  Verify the AuralWeaveAPO WPF notification-area icon lifecycle.
.DESCRIPTION
  Opens the WPF app briefly, verifies tray creation, hide on minimize/X,
  and restoration, then exits via the same code path used by the tray menu.
  Does not access audio streams, change audio drivers, or edit OEM effects.
#>
[CmdletBinding()]
param(
    [string]$ExePath
)
$ErrorActionPreference='Stop'
$root=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
if(!$ExePath){
    $ExePath=Join-Path $root 'build\desktop\AuralWeaveAPO.exe'
}
if(!(Test-Path -LiteralPath $ExePath)){
    throw "Desktop executable does not exist: $ExePath"
}
$report=Join-Path $root 'build\apo\ui-tray-selftest.txt'
New-Item -ItemType Directory -Path (Split-Path $report -Parent) -Force|Out-Null
if(Test-Path -LiteralPath $report){Remove-Item -LiteralPath $report -Force}
$exe=(Resolve-Path -LiteralPath $ExePath).Path
$process=Start-Process -FilePath $exe -ArgumentList @('--tray-self-test',('"'+$report+'"')) -PassThru -ErrorAction Stop
try{
    if(!$process.WaitForExit(8000)){
        throw 'Tray UI test timed out; check for startup dialogs or a failed shutdown.'
    }
    if($process.ExitCode -ne 0){throw "Tray UI process exit code: $($process.ExitCode)"}
    if(!(Test-Path -LiteralPath $report)){throw 'Tray self-test report was not created.'}
    $result=Get-Content -LiteralPath $report -Raw -Encoding UTF8
    if($result -match '(?m)^FAIL:' -or $result -notmatch 'PASS: Window X hides to tray'){
        throw ("Tray regression failed: " + [Environment]::NewLine + $result)
    }
    Write-Host $result.TrimEnd()
}finally{
    if(!$process.HasExited){
        # Kill only the exact process started by this test, never the user's
        # other AuralWeaveAPO instances or Windows Audio Engine services.
        Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue
    }
    $process.Dispose()
}
