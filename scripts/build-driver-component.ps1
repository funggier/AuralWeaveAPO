#Requires -Version 5.1
<#
.SYNOPSIS
  Build and validate the unsigned Windows 11 APO component driver prototype.
.DESCRIPTION
  Generates a driver-store component package only. Does not install/attach it.
  Windows 10 Realtek deployment needs a different validated component and
  signed OEM-compatible extension INF; neither is silently installed here.
#>
[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$root=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$inputInf=Join-Path $root 'drivers\win11\AuralWeaveAPOComponent.inf'
$inputDll=Join-Path $root 'build\apo\AuralWeaveAPO.dll'
$staging=Join-Path $root 'build\driver\win11'
$verifier='C:\Program Files (x86)\Windows Kits\10\Tools\10.0.28000.0\x64\infverif.exe'
$inf2cat='C:\Program Files (x86)\Windows Kits\10\bin\10.0.28000.0\x86\Inf2Cat.exe'
foreach($path in @($inputInf,$inputDll,$verifier,$inf2cat)){
 if(!(Test-Path -LiteralPath $path)){throw "Missing driver build prerequisite: $path"}
}
New-Item -Path $staging -ItemType Directory -Force|Out-Null
$stagedInf=Join-Path $staging 'AuralWeaveAPOComponent.inf'
$stagedDll=Join-Path $staging 'AuralWeaveAPO.dll'
$cat=Join-Path $staging 'AuralWeaveAPO.cat'
foreach($p in @($stagedInf,$stagedDll,$cat)){
 if(Test-Path $p){Remove-Item $p -Force}
}
Copy-Item -LiteralPath $inputInf -Destination $stagedInf -ErrorAction Stop
Copy-Item -LiteralPath $inputDll -Destination $stagedDll -ErrorAction Stop
& $verifier /w $stagedInf
if($LASTEXITCODE -ne 0){throw 'Windows driver INF verification failed.'}
& $inf2cat ('/driver:'+$staging) '/os:10_CO_X64'
if($LASTEXITCODE -ne 0){throw 'Windows driver Inf2Cat signability failed.'}
if(!(Test-Path $cat)){throw 'Expected unsigned catalog was not generated.'}
$signDll=(Get-AuthenticodeSignature -LiteralPath $stagedDll).Status
$signCat=(Get-AuthenticodeSignature -LiteralPath $cat).Status
$result=[ordered]@{
 Target='Windows 11 x64 component prototype only'
 DriverComponentInf=$stagedInf
 ComponentValidated=$true
 CatalogGenerated=$true
 CatalogSigned=($signCat -eq 'Valid')
 DllSigned=($signDll -eq 'Valid')
 RealtekExtensionInfValidated=$false
 RealtekLineInAttached=$false
 Windows10Compatible=$false
 Deployable=$false
 Note='Unsigned proof of INF layout; DO NOT install on active audio hardware. Requires a supported signed extension INF, Microsoft-compatible signing and actual audiodg verification.'
}
$result|ConvertTo-Json -Depth 5
