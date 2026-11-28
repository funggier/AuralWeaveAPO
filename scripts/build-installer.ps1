#Requires -Version 5.1
[CmdletBinding()]
param([switch]$SkipPublish)
$ErrorActionPreference='Stop'
$root=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$iss=Join-Path $root 'installer\AuralWeaveAPO.iss'
$exe=Join-Path $root 'dist\AuralWeaveAPO-Setup-x64.exe'
$compilerCandidates=@(
 'C:\Program Files (x86)\Inno Setup 6\ISCC.exe',
 'C:\Program Files\Inno Setup 6\ISCC.exe',
 'C:\ProgramData\chocolatey\bin\ISCC.exe')
$iscc=$compilerCandidates | Where-Object {Test-Path -LiteralPath $_} | Select-Object -First 1
if(!$iscc){throw 'Inno Setup 6 compiler (ISCC.exe) is required.'}
& (Join-Path $PSScriptRoot 'create-installer-art.ps1')
if(!$?){throw 'Creating branded wizard assets failed.'}
if(!$SkipPublish){
 & (Join-Path $PSScriptRoot 'build-apo-ui.ps1') -SelfContained
 if(!$?){throw 'AuralWeaveAPO self-contained UI publish failed.'}
}
$stage=Join-Path $root 'build\desktop'
if(!(Test-Path -LiteralPath (Join-Path $stage 'AuralWeaveAPO.exe'))){throw 'Built AuralWeaveAPO.exe is missing.'}
if(Test-Path -LiteralPath $exe){Remove-Item -LiteralPath $exe -Force}
& $iscc /Qp $iss
if($LASTEXITCODE -ne 0){throw "Inno Setup compiler failed, exit: $LASTEXITCODE"}
if(!(Test-Path -LiteralPath $exe)){throw 'Installer EXE is missing after compilation.'}
$file=Get-Item -LiteralPath $exe
$auth=Get-AuthenticodeSignature -LiteralPath $exe
Write-Host ('INSTALLER_PATH='+$file.FullName)
Write-Host ('INSTALLER_BYTES='+$file.Length)
Write-Host ('INSTALLER_SHA256='+(Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash)
Write-Host ('INSTALLER_SIGNATURE='+$auth.Status)
Write-Host 'Installer includes branded GUI, Repair, Windows Uninstaller, and self-contained WPF application.'
Write-Host 'This EXE does not install a signed APO driver or alter OEM Realtek sound effects.'
