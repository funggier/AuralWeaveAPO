#Requires -Version 5.1
[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Drawing
$root=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$logo=Join-Path $root 'src\AuralWeaveAPO.Desktop\Assets\AuralWeave-Monochrome.png'
$out=Join-Path $root 'installer\assets'
New-Item -ItemType Directory -Path $out -Force|Out-Null
$source=[System.Drawing.Image]::FromFile($logo)
try{
 foreach($spec in @(
    @{Name='wizard-large.png';W=260;H=440;Size=190;Y=66;Small=$false},
    @{Name='wizard-small.png';W=90;H=90;Size=73;Y=8;Small=$true}
  )){
   $bmp=New-Object System.Drawing.Bitmap($spec.W,$spec.H)
   try{
     $g=[System.Drawing.Graphics]::FromImage($bmp)
     try{
       $g.SmoothingMode=[System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
       $g.InterpolationMode=[System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
       $g.TextRenderingHint=[System.Drawing.Text.TextRenderingHint]::AntiAliasGridFit
       $g.Clear([System.Drawing.Color]::FromArgb(22,27,34))
       $x=[int](($spec.W-$spec.Size)/2)
       $g.DrawImage($source,$x,$spec.Y,$spec.Size,$spec.Size)
       if(!$spec.Small){
         $line=New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(80,95,107),1)
         $g.DrawLine($line,22,286,238,286)
         $line.Dispose()
         $font=New-Object System.Drawing.Font('Segoe UI',18,[System.Drawing.FontStyle]::Bold,[System.Drawing.GraphicsUnit]::Pixel)
         $sub=New-Object System.Drawing.Font('Segoe UI',11,[System.Drawing.FontStyle]::Regular,[System.Drawing.GraphicsUnit]::Pixel)
         $brush=New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(241,245,249))
         $soft=New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(155,165,177))
         try{
           $g.DrawString('AuralWeaveAPO',$font,$brush,25,310)
           $g.DrawString('NATIVE AUDIO PROCESSING',$sub,$soft,25,348)
           $g.DrawString('Windows x64  |  Installer',$sub,$soft,25,376)
         }finally{$font.Dispose();$sub.Dispose();$brush.Dispose();$soft.Dispose()}
       }
     }finally{$g.Dispose()}
     $destination=Join-Path $out $spec.Name
     $bmp.Save($destination,[System.Drawing.Imaging.ImageFormat]::Png)
     Write-Host ('Created '+$destination+' ('+$spec.W+'x'+$spec.H+')')
   }finally{$bmp.Dispose()}
  }
}finally{$source.Dispose()}
