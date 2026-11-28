#Requires -Version 5.1
[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
# Microsoft SYSTEM_CODEINTEGRITY_INFORMATION is class 103, bit 0x2 is TESTSIGN.
# This queries the RUNNING kernel, unlike bcdedit which reads the NEXT boot.
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class AuralWeaveCodeIntegrity {
  [StructLayout(LayoutKind.Sequential)]
  public struct Status {
    public UInt32 Length;
    public UInt32 CodeIntegrityOptions;
  }
  [DllImport("ntdll.dll")]
  public static extern Int32 NtQuerySystemInformation(
    Int32 informationClass, ref Status status, UInt32 length, out UInt32 returned);
  public static UInt32 ReadOptions() {
    Status status = new Status { Length = 8, CodeIntegrityOptions = 0 };
    UInt32 received;
    Int32 rc = NtQuerySystemInformation(103, ref status, 8, out received);
    if (rc != 0 || received != 8) throw new InvalidOperationException(
      "NtQuerySystemInformation failed NTSTATUS=0x" + rc.ToString("X8"));
    return status.CodeIntegrityOptions;
  }
}
'@
$options=[AuralWeaveCodeIntegrity]::ReadOptions()
$boot=(& bcdedit /enum '{current}') -join [Environment]::NewLine
$configured=[bool]($boot -match '(?im)^\s*testsigning\s+Yes\s*$')
$active=(($options -band 0x2) -ne 0)
[pscustomobject][ordered]@{
 BcdTestSigningConfigured=$configured
 RunningKernelTestSigningActive=$active
 CodeIntegrityOptionsHex=('0x{0:X8}' -f $options)
 LastBoot=(Get-CimInstance Win32_OperatingSystem).LastBootUpTime
 RebootRequiredToActivate=($configured -and !$active)
 Note='Read-only query. No audio service, boot setting or device modified.'
}|ConvertTo-Json -Depth 4
