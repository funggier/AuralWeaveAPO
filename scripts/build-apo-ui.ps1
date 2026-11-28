#Requires -Version 5.1
[CmdletBinding()]
param([switch]$SelfContained,[switch]$SkipSelfTest)
$ErrorActionPreference='Stop'
$root=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$project=Join-Path $root 'src\AuralWeaveAPO.Desktop\AuralWeaveAPO.Desktop.csproj'
$out=Join-Path $root 'build\desktop'
$flags=@('publish',$project,'--configuration','Release','--runtime','win-x64',
 '--self-contained',$(if($SelfContained){'true'}else{'false'}),
 '--output',$out,'--nologo','--verbosity','quiet')
& dotnet @flags
if($LASTEXITCODE -ne 0){throw "WPF publish failed: $LASTEXITCODE"}
$exe=Join-Path $out 'AuralWeaveAPO.exe'
if(!(Test-Path -LiteralPath $exe)){throw 'AuralWeaveAPO.exe missing after publish.'}
if(!$SkipSelfTest){
 $report=Join-Path $root 'build\apo\ui-endpoint-selftest.txt'
 New-Item -ItemType Directory -Path (Split-Path $report -Parent) -Force|Out-Null
 if(Test-Path $report){Remove-Item $report -Force}
 $proc=Start-Process -FilePath $exe -ArgumentList @('--self-test',('"'+$report+'"')) -Wait -PassThru
 if($proc.ExitCode -ne 0 -or !(Test-Path $report)){
   throw "AuralWeaveAPO UI self-test failed: $($proc.ExitCode)"
 }
 Get-Content -LiteralPath $report | ForEach-Object {Write-Host $_}
}
Write-Host "Built standalone AuralWeave-themed APO application: $exe"
Write-Host 'No Windows audio endpoints, services, drivers or OEM effects were changed.'
