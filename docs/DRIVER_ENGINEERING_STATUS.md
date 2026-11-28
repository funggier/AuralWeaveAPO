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

Windows 10 uses SoftwareComponent, not AudioProcessingObject. The current
WDK rejects HKR under SoftwareComponent and modern isolation checks also
reject legacy HKCR; the installed Realtek oem43.inf exhibits the same
HKCR isolation warnings. See Windows 10 prototype results below.

Build unsigned prototype WITHOUT modifying Windows:

    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\build-driver-component.ps1

## Windows 10 prototypes (not installed)

Two additional pieces have been created from inspection of the actual
signed Realtek packages:

- drivers/win10/AuralWeaveAPOComponent.inf uses the SoftwareComponent
  setup class and Windows 10 legacy HKCR CLSID/AudioEngine registration,
  following the installed oem43.inf Realtek Audio Effects Component.
- drivers/win10/AuralWeaveAPORealtekExtension.inf is restricted to
  HDAUDIO\FUNC_01&VEN_10EC&DEV_0897&SUBSYS_18491897, adding the
  matching APO child component only, with a separate ExtensionId.
  **It deliberately contains no FX AddReg and cannot cause audio
  to pass through AuralWeaveAPO.** This stage does not modify OEM FX.

WDK 10.0.28000 results:
- Both packages pass Inf2Cat /os:10_VB_X64 signability and produce
  unsigned catalog files with no warnings.
- The exact-Realtek extension scaffold passes InfVerif /w.
- The Windows 10 SoftwareComponent APO INF does NOT pass current
  InfVerif /w because it uses legacy HKCR registration rather than
  modern HKR. **The same modern verifier rejects HKCR registration in
  the signed Realtek oem43.inf installed on this machine.** That is
  evidence of a version-specific validation rules conflict, NOT proof
  that our unsigned INF is production-acceptable.
- No package has a valid driver signature, no vendor-preserving SFX/MFX/EFX
  association has been established, and none has been installed.

Build both offline prototypes without touching Windows audio:

    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\build-win10-driver-prototypes.ps1

A signed component and an OEM-compatible effect association are still
required. The on-machine driver package must not be overwritten to
"test" this proof of concept during active audio use.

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