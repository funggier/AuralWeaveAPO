# Driver installation engineering status

## Goal

Process the original physical Realtek Line In before audio reaches Discord,
OBS and other applications which still select that same Windows input device.

The native APO chain is implemented and COM-tested: up to 64 ordered filter
instances, Gain, Gate, EQ, Compressor, Limiter and RNNoise Standard.
It is NOT yet executing inside Windows Audio Engine for the original Line In.

Microsoft's componentized driver architecture uses (1) a signed extension
INF on the hardware audio driver that creates an APO software component and
adds effects on the correct KS interface, plus (2) the APO component INF to
install the DLL, COM CLSIDs and audio-engine registration.

## Read-only observations on Windows 10 Pro 22H2

- OS build 19045, x64.
- Realtek(R) Audio 6.0.9879.1, driver INF oem42.inf.
- Physical parent hardware ID:
  HDAUDIO\FUNC_01&VEN_10EC&DEV_0897&SUBSYS_18491897&REV_1004.
- Line In already has Realtek Composite Endpoint Effect
  {AB3B404A-B18F-4b4f-B91F-77F2DE95EB18}; do not replace it with an
  unsupported legacy FxProperties override.
- APO DLL signature: NotSigned. No eligible private-key Code Signing
  certificate found in the machine's certificate stores.
- Current native DLL has IAudioSystemEffects2/GetEffectsList support and
  COM offline tests pass. No audiodg.exe activation demonstrated.
- A 2-second non-invasive shared capture attempt with Line In returned
  AUDCLNT_E_DEVICE_IN_USE (0x8889000A). No client was terminated,
  no recording saved and no Windows device setting changed.
- Windows "Enable audio enhancements" is a separate master toggle from
  the AuralWeaveAPO application preference.

## Driver package progress

Source: drivers/win11/AuralWeaveAPOComponent.inf

The Windows 11 x64 component-INF prototype uses AudioProcessingObject
class, x64 build >= 22000 model decoration, DriverStore copy destination 13,
HKR COM registration and capture/render AudioEngine metadata.

Tested against WDK 10.0.28000:
- InfVerif.exe /w: PASS.
- Inf2Cat.exe /driver:<staging> /os:10_CO_X64: PASS, no warnings.
- Catalog is generated but not signed; DLL is also unsigned.
- An extension INF is NOT provided or installed, so it cannot attach audio.

Windows 10 still needs its own correct component INF and a compatible
signed Realtek-specific extension INF. A trial with the Windows 10
SoftwareComponent setup class failed current WDK InfVerif rule 2661 for
HKR AudioEngine registration. Official Windows driver documentation
differentiates the setup classes by OS version. Therefore do not
substitute the Windows 11 class onto Windows 10 without validation.

Build unsigned prototype WITHOUT modifying Windows:

    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\build-driver-component.ps1

## What is necessary for real Line In processing

1. Identify Realtek KS Wave/Topology interface names, pin categories and
   existing capture Stream/Mode/Endpoint effect associations. The Windows
   MMDevice endpoint GUID alone cannot select a driver INF interface.
2. Design a signed extension INF adding AuralWeaveAPO to the correct capture
   effects graph without overriding the Realtek composite effects.
3. Validate a Windows 10 target INF with an appropriate WDK/HLK toolchain.
4. Obtain proper driver-package/catalog and user-mode APO code signatures
   plus any necessary Microsoft Hardware Dev Center approval.
5. Test with a rollback-safe spare audio device, then the physical Line In.
   Confirm APOInitSystemEffects2, LockForProcess and APOProcess execute in
   audiodg.exe and validate audible, non-silent results in OBS/Discord.
6. Test processing-mode selection (shared / RAW / exclusive), crash
   recovery, driver updates and safe uninstall.

The desktop graphical installer currently installs the WPF app and its
Uninstaller/Repair, not a Windows audio driver. Do not change Windows
Protected Audio settings, disable signature checks, or overwrite Realtek
registry effects as a shortcut.

References:
https://learn.microsoft.com/en-us/windows-hardware/drivers/audio/implementing-audio-processing-objects
https://learn.microsoft.com/en-us/windows-hardware/drivers/audio/audio-processing-object-architecture
https://github.com/microsoft/Windows-driver-samples/tree/main/audio/sysvad/TabletAudioSample
