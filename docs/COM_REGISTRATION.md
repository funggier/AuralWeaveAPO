# COM-only installation: verified on Windows 10

This procedure tests the native Capture/Render APO classes **without binding them
to a recording/playback endpoint**. It is NOT a complete system-audio installer.
In particular, Discord/OBS still receive the original Line In waveform, NOT
AuralWeaveAPO processing, until a supported extension/component INF associates
the APO with the hardware.

## Results (28 November 2026)

- The test shell was elevated (Administrator).
- Both APO CLSIDs were registered successfully using regsvr32 and the DLL was
  staged at C:\Program Files\AuralWeaveAPO\AuralWeaveAPO.dll.
- The COM class keys were created under HKLM\SOFTWARE\Classes\CLSID.
- The APO metadata keys were created under
  HKLM\SOFTWARE\Classes\AudioEngine\AudioProcessingObjects.
- Both classes activated using CoCreateInstance from the registry.
- Both COM objects processed 512 nonzero synthetic float32 stereo frames at
  48 kHz without allocating or accessing external audio hardware.
- The installer was explicitly unregistered and then registered again: all
  owned COM/APO keys were fully removed and recreated, without residue.
- The Realtek OEM capture Composite Endpoint Effect GUID was identical before
  and after the registration/unregistration tests.
- The input device continued to report Windows PnP Status=OK.
- Actual shared-mode Line In capture was blocked by AUDCLNT_E_DEVICE_IN_USE
  (0x8889000A). No applications were terminated; exclusive-device preferences
  were not changed. A successful registered COM test does NOT validate
  runtime audiodg.exe activation.
- The local APO DLL remains unsigned. Registration never disables Windows
  Protected Audio, driver signing, or Secure Boot.

## Commands

All commands assume the repository root in a PowerShell session.

Build unsigned prototype:
    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\build-apo.ps1

Inspect COM state (no elevation required):
    .\scripts\register-com-only.ps1 -Action Status -AsJson

Register with Administrator privileges (does NOT attach to devices):
    .\scripts\register-com-only.ps1 -Action Register -Confirm

Test two registered Capture/Render COM classes with synthetic samples:
    .\build\apo\AuralWeaveAPORegisteredSmoke.exe

Undo COM registration and remove our staged DLL (Administrator):
    .\scripts\register-com-only.ps1 -Action Unregister -Confirm

Run a read-only Line In diagnostics pass:
    .\scripts\test-linein.ps1 -PreflightOnly -AsJson

## System safety

Never run registry editing scripts to force unsigned APO loading. The user's
Realtek device already uses RtkRecEFX via a composite endpoint effect; do NOT
overwrite that effect or use a global legacy effect GUID as a substitute for a
driver-specific supported association. A driver-specific signed Extension INF
and componentized APO package remain necessary for dependable installation.

The COM-only installer records ownership in
C:\ProgramData\AuralWeaveAPO\com-only.json. Its uninstaller verifies both COM
DLL paths, the installed DLL hash and the ownership record before removing
anything. It refuses to unregister if active endpoint association records
are present. Temporary failures preserve artifacts for manual inspection
instead of silently modifying unrelated endpoints.

Windows PowerShell 5.1 may not wait for GUI-subsystem programs such as
regsvr32.exe when invoked using the call operator directly. Registration
and unregistration now use Start-Process -Wait -PassThru and verify both
COM class keys and APO engine metadata keys. This was confirmed with a
successful register -> unregister -> re-register test.

See OFFICIAL_DRIVER_INSTALLATION_PLAN.md for the remaining driver-package,
signing, and OEM effect-coexistence requirements.
