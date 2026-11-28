#Requires -Version 5.1
<#
.SYNOPSIS
  Build unsigned Windows 10 x64 APO component + exact-Realtek extension prototypes.
.DESCRIPTION
  Does NOT execute pnputil, install drivers, manipulate FxProperties,
  restart Windows Audio or overwrite the active Realtek software component.
  The exact Realtek extension is component-only and has NO audio FX association.
#>
[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$root=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$verifier='C:\Program Files (x86)\Windows Kits\10\Tools\10.0.28000.0\x64\infverif.exe'
$inf2cat='C:\Program Files (x86)\Windows Kits\10\bin\10.0.28000.0\x86\Inf2Cat.exe'
$dll=Join-Path $root 'build\apo\AuralWeaveAPO.dll'
foreach($p in @($verifier,$inf2cat,$dll)){
 if(!(Test-Path -LiteralPath $p)){throw "Missing prerequisite: $p"}
}
$results=@()
foreach($spec in @(
 @{Name='Win10ApoComponent';Source='drivers\win10\AuralWeaveAPOComponent.inf';
   Stage='build\driver\win10';Inf='AuralWeaveAPOComponent.inf';
   Cat='AuralWeaveAPO.cat';ContainsDll=$true},
 @{Name='Win10RealtekExtensionScaffold';Source='drivers\win10\AuralWeaveAPORealtekExtension.inf';
   Stage='build\driver\win10-extension';Inf='AuralWeaveAPORealtekExtension.inf';
   Cat='AuralWeaveAPORealtekExtension.cat';ContainsDll=$false}
)){
 $src=Join-Path $root $spec.Source
 $stage=Join-Path $root $spec.Stage
 $dstInf=Join-Path $stage $spec.Inf
 $catalog=Join-Path $stage $spec.Cat
 if(!(Test-Path $src)){throw "Missing source $src"}
 New-Item -ItemType Directory -Path $stage -Force|Out-Null
 foreach($f in @($dstInf,$catalog,(Join-Path $stage 'AuralWeaveAPO.dll'))){
  if(Test-Path $f){Remove-Item -LiteralPath $f -Force}
 }
 Copy-Item $src $dstInf -Force
 if($spec.ContainsDll){Copy-Item $dll (Join-Path $stage 'AuralWeaveAPO.dll') -Force}
 $verificationLog=Join-Path $stage 'infverif-wdk28000.txt'
 $verifyOutput=@(& $verifier /w $dstInf 2>&1 | ForEach-Object {"$_"})
 $verifyCode=$LASTEXITCODE
 [IO.File]::WriteAllLines($verificationLog,$verifyOutput,[Text.UTF8Encoding]::new($false))
 # A modern isolation-rule check intentionally rejects the old HKCR
 # SoftwareComponent pattern, including the original signed Realtek oem43.inf.
 # Do not call that Win10 component 'InfVerif valid' until a suitable
 # Windows 10 target/WHQL validation workflow has been established.
 if(!$spec.ContainsDll -and $verifyCode -ne 0) {
  throw 'The Realtek extension scaffold failed modern WDK INF verification.'
 }
 if($spec.ContainsDll -and $verifyCode -ne 0) {
  $codes=@($verifyOutput|Select-String -Pattern 'ERROR\((\d+)\)' -AllMatches|
    ForEach-Object{$_.Matches}|ForEach-Object{$_.Groups[1].Value})
  $unexpected=@($codes | Where-Object{$_ -notin @('1320','1321','2660','2661')})
  if($unexpected.Count){throw ('Unexpected Win10 component errors: '+($unexpected -join ','))}
 }
 $catOutput=@(& $inf2cat ('/driver:'+$stage) '/os:10_VB_X64' 2>&1|
     ForEach-Object {"$_"})
 $catCode=$LASTEXITCODE
 [IO.File]::WriteAllLines((Join-Path $stage 'inf2cat-output.txt'),$catOutput,
      [Text.UTF8Encoding]::new($false))
 if($catCode -ne 0 -or !(Test-Path $catalog)){
  throw ('Catalog generation failed for '+$spec.Name+' exit='+$catCode)
 }
 $results += [pscustomobject][ordered]@{
  Package=$spec.Name
  InfVerifModernPass=($verifyCode -eq 0)
  CatalogSignabilityPass=$true
  CatalogSigned=((Get-AuthenticodeSignature $catalog).Status -eq 'Valid')
  HasAudioEffectAssociation=$false
  Installed=$false
  FullyValidatedForWindows10=$false
  MissingDeviceSpecificEffectRegistration=$true
 }
}
[pscustomobject][ordered]@{
 Target='Windows 10 x64 - offline prototypes only'
 Packages=$results
 OemReadOnlyEvidence='Signed Realtek oem43.inf uses SoftwareComponent + HKCR registrations; modern InfVerif /w rejects legacy HKCR registry isolation even on that installed OEM package.'
 CanProcessLineIn=$false
 CanInstallSafelyNow=$false
 AudioServicesTouched=$false
 DeviceDriversTouched=$false
}|ConvertTo-Json -Depth 5