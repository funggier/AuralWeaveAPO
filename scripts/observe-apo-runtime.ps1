#Requires -Version 5.1
<#
.SYNOPSIS
  Read-only observer of the isolated Capture APO's opt-in realtime counters.
.DESCRIPTION
  Does not attach a driver, change Windows settings, restart audiodg or open
  audio streams. A valid counter mapping plus a verified module in audiodg
  shows APOProcess ran, but does NOT prove that Discord/OBS received the audio.
  Enable the opt-in native probe BEFORE opening the audio stream by creating
  DiagnosticRuntimeProbeEnabled (DWORD 1) under HKLM\SOFTWARE\AuralWeaveAPO.
  The probe must be toggled via an ownership-aware management workflow.
#>
[CmdletBinding()]
param([int]$ProcessId=0,[switch]$AsJson,[string]$ReportPath)
$ErrorActionPreference='Stop'
if(!('AuralWeaveProbeReader' -as [type])) {
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
[StructLayout(LayoutKind.Sequential)]
public struct AuralWeaveProbeCounters {
    public UInt32 Magic;
    public UInt32 Version;
    public UInt32 Pid;
    public UInt32 Reserved;
    public Int64 InitializeCalls;
    public Int64 LockCalls;
    public Int64 APOProcessCalls;
    public Int64 ValidFrames;
}
public static class AuralWeaveProbeReader {
    [DllImport("kernel32.dll", EntryPoint="OpenFileMappingW",
        CharSet=CharSet.Unicode, SetLastError=true)]
    private static extern IntPtr OpenFileMapping(UInt32 access, bool inherit, string name);
    [DllImport("kernel32.dll", SetLastError=true)]
    private static extern IntPtr MapViewOfFile(IntPtr h, UInt32 access,
        UInt32 offsetHi, UInt32 offsetLo, UIntPtr bytes);
    [DllImport("kernel32.dll")] private static extern bool UnmapViewOfFile(IntPtr p);
    [DllImport("kernel32.dll")] private static extern bool CloseHandle(IntPtr h);
    public static AuralWeaveProbeCounters? Read(string name) {
        IntPtr h=OpenFileMapping(4, false, name);
        if(h==IntPtr.Zero) return null;
        try {
            IntPtr p=MapViewOfFile(h,4,0,0,new UIntPtr((uint)Marshal.SizeOf(typeof(AuralWeaveProbeCounters))));
            if(p==IntPtr.Zero) return null;
            try { return (AuralWeaveProbeCounters)Marshal.PtrToStructure(p, typeof(AuralWeaveProbeCounters)); }
            finally { UnmapViewOfFile(p); }
        } finally { CloseHandle(h); }
    }
}
'@ -ErrorAction Stop
}
$targets=if($ProcessId -gt 0){
  @(Get-Process -Id $ProcessId -ErrorAction SilentlyContinue)
}else{
  @(Get-Process -Name audiodg -ErrorAction SilentlyContinue)
}
$reports=@()
foreach($p in $targets) {
  $processName=[string]$p.ProcessName
  $moduleReadable=$true
  $moduleLoaded=$false
  $modulePath=$null
  $moduleSha256=$null
  $moduleSignature=$null
  try {
    $modules=@($p.Modules|Where-Object ModuleName -ieq 'AuralWeaveAPO.dll')
    $moduleLoaded=($modules.Count -eq 1)
    if($moduleLoaded){
      $modulePath=[string]$modules[0].FileName
      if($modulePath -and (Test-Path -LiteralPath $modulePath)){
        $moduleSha256=(Get-FileHash -LiteralPath $modulePath -Algorithm SHA256).Hash
        $moduleSignature=(Get-AuthenticodeSignature -LiteralPath $modulePath).Status.ToString()
      }
    }
  } catch { $moduleReadable=$false }
  $probe=$null
  $namespace=$null
  foreach($prefix in @('Global','Local')){
    $name=('{0}\AuralWeaveAPO.Trace.{1}' -f $prefix,$p.Id)
    $result=[AuralWeaveProbeReader]::Read($name)
    if($result.HasValue){$probe=$result.Value;$namespace=$prefix;break}
  }
  $valid=($null -ne $probe -and
      $probe.Magic -eq 0x50574141 -and $probe.Version -eq 1 -and
      $probe.Pid -eq $p.Id)
  $confirmed=($processName -ieq 'audiodg' -and
      $moduleLoaded -and $moduleSignature -eq 'Valid' -and
      $modulePath -like '*\DriverStore\FileRepository\*\AuralWeaveAPO.dll' -and
      $valid -and $probe.InitializeCalls -gt 0 -and
      $probe.LockCalls -gt 0 -and $probe.APOProcessCalls -gt 0 -and
      $probe.ValidFrames -gt 0)
  $reports += [pscustomobject][ordered]@{
    ProcessName=$processName
    ProcessId=$p.Id
    ProcessSessionId=$p.SessionId
    ModuleInspectionAvailable=$moduleReadable
    ApoDllModuleLoaded=$moduleLoaded
    ApoDllPath=$modulePath
    ApoDllSha256=$moduleSha256
    ApoDllSignature=$moduleSignature
    ModuleIsSignedDriverStoreFile=($moduleSignature -eq 'Valid' -and
      $modulePath -like '*\DriverStore\FileRepository\*\AuralWeaveAPO.dll')
    SharedProbePresent=($null -ne $probe)
    ProbeValid=[bool]$valid
    ProbeNamespace=$namespace
    InitializeCalls=if($valid){$probe.InitializeCalls}else{$null}
    LockForProcessCalls=if($valid){$probe.LockCalls}else{$null}
    APOProcessCalls=if($valid){$probe.APOProcessCalls}else{$null}
    ValidFrames=if($valid){$probe.ValidFrames}else{$null}
    AudiodgAPOProcessConfirmed=[bool]$confirmed
    DiscordOrObsAudioConfirmed=$false
  }
}
$report=[pscustomobject][ordered]@{
  Timestamp=(Get-Date).ToString('o')
  ReadOnly=$true
  TargetProcessCount=$reports.Count
  Processes=$reports
  AtLeastOneAudiodgProcessing=@($reports|Where-Object AudiodgAPOProcessConfirmed).Count -gt 0
  Notes=@(
    'No probe is expected until the new signed APO DLL is bound and the runtime probe explicitly enabled.',
    'Module loaded and callback frames are separate evidence; they do not prove processed waveform or Discord/OBS reception.',
    'Do not disable Protected Audio, force driver installation, or restart audio merely to make this test pass.'
  )
}
if($ReportPath) {
  $folder=Split-Path -Parent $ReportPath
  if(!(Test-Path -LiteralPath $folder)){New-Item -Path $folder -ItemType Directory -Force|Out-Null}
  [IO.File]::WriteAllText($ReportPath,($report|ConvertTo-Json -Depth 7),[Text.UTF8Encoding]::new($false))
}
if($AsJson){$report|ConvertTo-Json -Depth 7}else{$report|Format-List}
