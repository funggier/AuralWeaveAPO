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
- In-place/out-of-place float32 processing, passthrough and adjustable gain (0–400%), noise gate (-80 to 0 dBFS), 3/5/7-band EQ (-12 to +12 dB per band), multichannel-linked compressor (threshold -60 to 0 dBFS, ratio 1–20, attack 1–100 ms, release 10–1000 ms, makeup gain 0–24 dB), zero-lookahead limiter (-24 to 0 dBFS), silent-frame propagation. DSP is prepared in LockForProcess, while the real-time callback does no memory allocation, locking, or registry I/O.
- Registry DWORD settings under HKLM\SOFTWARE\AuralWeaveAPO (Capture / Render prefixes): GainPercent, GateEnabled, GateThresholdDb, EqEnabled, EqBands, EqBand1Offset through EqBand7Offset, CompressorEnabled, CompressorThresholdDb, CompressorRatioX10, CompressorAttackMs, CompressorReleaseMs, CompressorMakeupDb, LimiterEnabled, LimiterCeilingDb. Thresholds are stored as positive absolute dB values and converted to negative dBFS in the APO. EQ band offsets use DWORD 0–24 representing gain -12..+12 dB; ratio X10 is a DWORD 10–200 representing ratio 1–20. Read only at APO initialization; new streams load updated settings.
- COM registration exports DllRegisterServer and DllUnregisterServer. These do not bind an endpoint by themselves.
- AuralWeave Gain, Gate, EQ and Compressor algorithms have been adapted for the APO, including multichannel-safe per-band DSP state. The old AuralWeave DSP code is still retained in the repository. Original AuralWeave RNNoise v0.1.1 is now compiled into the native APO and has been tested in stereo. Arbitrary third-party VST plugins are NOT loaded inside audiodg.exe: that requires a safe external host and communications protocol.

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

Configure ordered native Gain -> Gate -> EQ -> Compressor -> Limiter stages (admin; settings shared per direction across APO instances):

    .\scripts\manage-apo.ps1 -Action SetFilters -Direction Capture -GainPercent 100 -GateEnabled -GateThresholdDb 55 -EqEnabled -EqBands 3 -EqDb @(0,0,0) -CompressorEnabled -CompressorThresholdDb 18 -CompressorRatioX10 30 -CompressorAttackMs 10 -CompressorReleaseMs 150 -LimiterEnabled -LimiterCeilingDb 1 -Confirm

Inspect filters without elevation:

    .\scripts\manage-apo.ps1 -Action GetFilters -Direction Capture -AsJson

## Quality gates

- [x] Independent public repository and cloned history.
- [x] Separate compiled Capture and Render native COM classes.
- [x] Offline COM audio-format/LockForProcess/real-time passthrough/silent handling smoke test passes on Windows x64.
- [x] Native DSP regression tests pass for Gain, Gate, 7-band EQ, Compressor, Limiter, six-channel audio, audio-block chunk invariance, nonfinite handling and invalid configuration.
- [x] Development-only endpoint discover/install/uninstall scaffolding.
- [x] Read-only Preflight of Realtek(R) Line In (Windows 10, driver 6.0.9879.1 from oem42.inf) recognizes an existing Composite Endpoint Effect and marks the experimental override as ineligible. No Windows endpoint changes performed.
- [ ] Test live Capture: Line In -> APO -> Discord/OBS.
- [ ] Test live Render: media -> APO -> actual speaker/headphones.
- [ ] Confirm coexisting vendor APO behavior and protected mode.
- [x] Port and qualify Gain, Noise Gate, 3/5/7-band EQ, Compressor and Limiter core stages to the APO.
- [ ] Complete live APO attachment, out-of-process VST host IPC, and real-device non-silent audio verification. Original RNNoise, dynamic ordering and per-device settings are native-tested.
- [ ] Signed official INF deployment for supported hardware, transactional product installer.
- [ ] Tested audio recovery, release packaging, upgrade and uninstall.

## Microsoft references

https://learn.microsoft.com/en-us/windows-hardware/drivers/audio/implementing-audio-processing-objects
https://learn.microsoft.com/en-us/windows-hardware/drivers/dashboard/deploying-audio-processing-objects
https://learn.microsoft.com/en-us/windows-hardware/drivers/audio/audio-processing-object-architecture
## What is necessary before Line In installation

The inspected Realtek Line In uses a signed third-party HDAUDIO driver and an existing Composite Endpoint Effect. Adding a different legacy EFX registry property is not guaranteed to chain effects correctly; this project's experimental installer now blocks this device. Deployment via a supported, signed hardware-specific extension INF and an interoperable effect architecture must be investigated and tested first. The GitHub build artifact is unsigned and is **not** a certified driver or a safe one-click installation for all devices.
## Current processing chain

For each endpoint stream the native graph now supports **up to 64 ordered repeated stages**: Gain, Noise Gate, Equalizer, Compressor, Limiter, and RNNoise Standard. The StageSchemaVersion=2, StageCount, StageNKind, StageNEnabled and StageN parameter DWORDs store each independent instance. The legacy five-stage registry format remains supported. Filter configuration is read from HKLM once during APO initialization, and prepared off the real-time callback when the engine calls LockForProcess. The APO preserves a zero-extra-buffering synchronous process model. New settings apply when the client opens a new stream. VST hosting inside the protected Windows Audio Engine is deliberately excluded pending isolation/security design.

## Physical Realtek Line In Preflight

Windows 10 Pro 22H2 / Realtek(R) Audio 6.0.9879.1 (oem42.inf) with HDAUDIO hardware IDs. The endpoint already declares a Composite Endpoint Effect CLSID, so the experimental registry override must **not** replace or add competing EFX settings. The read-only Preflight reports ExperimentalOverrideEligible=false; official INF, signing and effect compatibility remain blocked work. This finding does not imply a Microsoft license fee; code-signing and driver-distribution requirements are separate.

## November 28 live diagnostic and official installer research

See [OFFICIAL_DRIVER_INSTALLATION_PLAN.md](OFFICIAL_DRIVER_INSTALLATION_PLAN.md). The native APO metadata now advertises IAudioProcessingObject as its registered interface, matching Microsoft SysVAD and the SDK; QueryInterface also supports IAudioSystemEffects. The COM smoke test checks this metadata. The new live probe uses Windows WASAPI capture and manually processes samples through our APO COM class **in the probe process only**; this does not activate an APO inside audiodg.exe or attach to a physical endpoint. Realtek Line In returned AUDCLNT_E_DEVICE_IN_USE while another client is using it, and no process was terminated. A VB-Audio capture endpoint instead ran 197 packets (378240 silent frames at 192 kHz stereo) successfully. This proves valid frame handling but not sound filtering. Diagnostic ZIP is unsigned, excludes a driver INF, and is not advertised as a production installer. Signed, hardware-specific extension + component INF still needed; current user shell is not elevated.

## Per-device enable/disable UI (November 28, 2026)

The original WinForms settings dialog has been replaced in Start Menu by a new AuralWeave-style WPF desktop application. It includes the
"Enable AuralWeaveAPO" checkbox with per-endpoint persistence. The native APO
gets the actual MMDevice endpoint ID during APOInitSystemEffects2 initialization
and reads its matching state from HKLM; OFF bypasses the DSP chain. Synthetic
tests with a genuine Realtek Line In IMMDevice and injected device collection
demonstrated OFF factor 1.0 and ON factor 2.0 with temporarily configured gain
200%; all previous settings were restored. The Windows Sound Advanced tab was
not modified or replaced. The system's "Enable audio enhancements" is a
separate master option and is currently unchecked in the user's screenshot.
The checkbox does not prove audio-engine activation: no signed driver package
has associated the APO with the endpoint. See DEVICE_TOGGLE.md.
## New endpoint-list / editor UI

See [DESKTOP_UI.md](DESKTOP_UI.md). The WPF app contains **Audio Endpoint APO** (Add, per-device Enable, Remove, Edit) and **AuralWeave APO** (per-endpoint Filter Card editor plus Back to Audio Endpoint APO). Each selected endpoint has its own settings, native stage order and preset state. Tests with two synthetic endpoint identities and actual WPF navigation verified Edit → Back → Edit the other endpoint did not share any Filter settings. Windows APO driver association remains unavailable without a signed compatible INF; the UI cannot itself enable processing in Discord yet.

## November 28: 64-stage/RNNoise and VST-host work

Original AuralWeave RNNoise v0.1.1 and StreamResampler were compiled into the APO. Native 64-stage graph, duplicate stages and RNNoise pass offline tests. The `AuralWeaveAPOVstHost.exe` was built from the original AuralWeave VST2/VST3 loader source and runs in a separate process, but its real-time IPC bridge is not complete and no third-party VST plugin was executed in the elevated build session. See FILTER_PARITY_AND_DEPLOYMENT.md and VST_HOST.md.
