# AuralWeaveAPO - Deployment and Safety

## Goal

Keep the original Windows Line In / microphone and speaker endpoints. Applications continue selecting the same device; the native Windows Audio Engine applies an installed APO directly, without routing captured audio through a separate WASAPI process.

Capture path: physical input -> Windows capture endpoint FX -> applications.
Render path: applications -> Windows render endpoint FX -> physical output.

## Implemented native component

- Windows x64 native COM DLL hosted by Windows Audio Engine (audiodg.exe) when correctly registered to a compatible endpoint.
- Capture CLSID: {E47AA197-5291-473D-985C-9221E4AA6381}
- Render CLSID: {4D805E1C-63A6-4E5C-A736-FAB66F339491}
- IAudioSystemEffects, IAudioProcessingObject, IAudioProcessingObjectConfiguration and IAudioProcessingObjectRT.
- In-place/out-of-place float32 processing, passthrough and adjustable gain (0–400%), noise gate (-80 to 0 dBFS), zero-lookahead limiter (-24 to 0 dBFS), silent-frame propagation. DSP is prepared in LockForProcess, while the real-time callback does no memory allocation, locking, or registry I/O.
- Registry DWORD settings under HKLM\SOFTWARE\AuralWeaveAPO (Capture / Render prefixes): GainPercent, GateEnabled, GateThresholdDb, LimiterEnabled, LimiterCeilingDb. Thresholds are stored as positive absolute dB values and converted to negative dBFS in the APO. Read only at APO initialization; new streams load updated settings.
- COM registration exports DllRegisterServer and DllUnregisterServer. These do not bind an endpoint by themselves.
- Old AuralWeave DSP code is retained in repository, but NOT yet connected to APO processing. Calling arbitrary VST/RNNoise DSP from audiodg.exe without proving real-time safety would be unsound.

## Deployment routes

**Supported production route:** driver extension INF associated with specific compatible hardware plus componentized APO INF, signed/approved according to Windows driver package rules. On Windows 10 the APO INF is SoftwareComponent class; on Windows 11 it is AudioProcessingObject class. This is *not yet implemented*. It requires compatible hardware/vendor effects, driver signing and real-device validation.

**Experimental developer route:** explicitly selected endpoint plus privileged FxProperties EFX override through scripts/manage-apo.ps1. This is NOT the recommended production path. The script:
1. Requires exact PnP AudioEndpoint instance ID and matching Capture/Render direction.
2. Requires administrator elevation, ExperimentalEndpointOverride flag, and PowerShell ShouldProcess confirmation (supports -WhatIf).
3. Checks DLL signature; unsigned builds require separate explicit AllowUnsigned switch (does not bypass OS protection).
4. Refuses to replace a different existing OEM EFX value **and** refuses when a Composite Endpoint Effect is already present. This is important for Realtek Line In devices.
5. Exports the entire endpoint FxProperties key as a .reg backup before any mutation.
6. Copies APO DLL to Program Files\AuralWeaveAPO and COM-registers it with regsvr32.
7. Writes only our EFX property; uninstall removes only our property and preserves other current effects.
8. Never automatically restarts Windows audio or disables security features.
9. Provides a read-only Preflight command reporting physical hardware IDs, INF, driver provider/version, existing direct/composite effects and signature status.

The registry override approach is **NOT supported by Microsoft as a general driver-independent installation method**. It can fail on OEM drivers, Windows upgrades, with ACL-restricted keys or protected audio. A successful registry write is NOT proof that audiodg.exe successfully loaded the DLL. Restore original endpoint configuration using backed-up .reg if recovery is needed.

## Usage (Windows PowerShell 5.1)

Build without touching active device configuration:

    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\build-apo.ps1

Discover exact instance IDs (read-only):

    powershell -NoProfile -File .\scripts\manage-apo.ps1 -Action List

Inspect installation state:

    powershell -NoProfile -File .\scripts\manage-apo.ps1 -Action Status

Read-only device Preflight (copy exact InstanceId from List):

    .\scripts\manage-apo.ps1 -Action Preflight -Direction Capture -EndpointId '<instance-id>' -AsJson

Developer-only endpoint attachment (ELEVATED; substitute an actual ID; DO NOT run on an important active call):

    .\scripts\manage-apo.ps1 -Action Install -Direction Capture -EndpointId 'SWD\MMDEVAPI\{0.0.1.00000000}.{YOUR-REAL-ENDPOINT-GUID}' -ExperimentalEndpointOverride -AllowUnsigned -Confirm

Preview first by using -WhatIf. Unsigned APO may be blocked by protected audio; there is NO supported security-bypass switch.

Developer-only endpoint detachment:

    .\scripts\manage-apo.ps1 -Action Uninstall -Direction Capture -EndpointId 'SWD\MMDEVAPI\{0.0.1.00000000}.{YOUR-REAL-ENDPOINT-GUID}' -Confirm

Gain changes (admin; apply when streams reopen):

    .\scripts\manage-apo.ps1 -Action SetGain -Direction Capture -GainPercent 100 -Confirm

Configure ordered native Gain -> Gate -> Limiter stages (admin; settings shared per direction across APO instances):

    .\scripts\manage-apo.ps1 -Action SetFilters -Direction Capture -GainPercent 100 -GateEnabled -GateThresholdDb 55 -LimiterEnabled -LimiterCeilingDb 1 -Confirm

Inspect filters without elevation:

    .\scripts\manage-apo.ps1 -Action GetFilters -Direction Capture -AsJson

## Quality gates

- [x] Independent public repository and cloned history.
- [x] Separate compiled Capture and Render native COM classes.
- [x] Offline COM audio-format/LockForProcess/real-time passthrough/silent handling smoke test passes on Windows x64.
- [x] Native DSP regression tests pass for Gain, Gate, Limiter, multi-channel output, nonfinite handling, and invalid configuration.
- [x] Development-only endpoint discover/install/uninstall scaffolding.
- [x] Read-only Preflight of Realtek(R) Line In (Windows 10, driver 6.0.9879.1 from oem42.inf) recognizes an existing Composite Endpoint Effect and marks the experimental override as ineligible. No Windows endpoint changes performed.
- [ ] Test live Capture: Line In -> APO -> Discord/OBS.
- [ ] Test live Render: media -> APO -> actual speaker/headphones.
- [ ] Confirm coexisting vendor APO behavior and protected mode.
- [x] Port and qualify Gain, Noise Gate, and Limiter core stages to the APO.
- [ ] Port and qualify remaining filter chain (EQ, compressor, RNNoise, VST), including real-time safety and off-thread plugin isolation.
- [ ] Signed official INF deployment for supported hardware, transactional product installer.
- [ ] Tested audio recovery, release packaging, upgrade and uninstall.

## Microsoft references

https://learn.microsoft.com/en-us/windows-hardware/drivers/audio/implementing-audio-processing-objects
https://learn.microsoft.com/en-us/windows-hardware/drivers/dashboard/deploying-audio-processing-objects
https://learn.microsoft.com/en-us/windows-hardware/drivers/audio/audio-processing-object-architecture
## What is necessary before Line In installation

The inspected Realtek Line In uses a signed third-party HDAUDIO driver and an existing Composite Endpoint Effect. Adding a different legacy EFX registry property is not guaranteed to chain effects correctly; this project's experimental installer now blocks this device. Deployment via a supported, signed hardware-specific extension INF and an interoperable effect architecture must be investigated and tested first. The GitHub build artifact is unsigned and is **not** a certified driver or a safe one-click installation for all devices.
