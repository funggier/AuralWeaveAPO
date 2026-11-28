# AuralWeaveAPO

**Windows Audio Processing Objects for direct Capture and Render processing.**

This independent, installed-Windows-audio project was copied from [AuralWeave](https://github.com/funggier/AuralWeave). The original AuralWeave repository remains unchanged.

## Signal paths

- **Capture:** Line In / Microphone -> Windows Capture APO -> Discord, OBS or any compatible application selecting the **same original input device**.
- **Render:** application audio -> Windows Render APO -> original speaker or headphone device.

Once deployed to a supported endpoint, this requires **no virtual microphone, virtual driver, or WASAPI relay**.

## Current state

**Native APO prototype compiled, COM-registered, and tested on an elevated Windows 10 machine; actual Windows audio endpoint association/activation has NOT been verified.** It is not yet a complete installed audio-processing product.

Implemented:
- Separate 64-bit COM Capture and Render APO classes and GUIDs.
- IAudioSystemEffects plus Windows Audio Processing Object interfaces.
- Float32 passthrough, gain (0–400%), noise gate (−80 to 0 dBFS), EQ (3/5/7 bands; −12 to +12 dB), compressor, and zero-lookahead limiter (−24 to 0 dBFS); no extra buffering, locks, file I/O or registry access in the real-time callback.
- Build script, COM audio-graph smoke test, native DSP tests, and explicit experimental per-endpoint install/uninstall manager.
- Device and parent-driver Preflight (read-only) detects signed-package requirements, vendor Composite Endpoint Effects and incompatible overrides.
- Tested COM-only Register / Unregister / Re-register cycle on Windows 10 with SHA-256 ownership, explicit wait for regsvr32 completion, and verification that original Realtek composite effects are unchanged.
- A separate **AuralWeaveAPO Device Properties** window with per-device **Enable AuralWeaveAPO** checkbox, installed in the Windows Start Menu. ON/OFF is a persistent *preference only* until the APO is associated with the selected endpoint via a supported driver package.

Not implemented/verified yet:
- Actual binding of a supported driver endpoint using an officially signed extension/component INF.
- Capture/render end-to-end signal tests and latency/dropout validation.
- Safe interoperability with all OEM endpoint enhancements.
- Integrating the remaining RNNoise/VST filters into audiodg.exe (source is present but not connected). The APO currently uses a fixed Gain → Noise Gate → EQ → Compressor → Limiter order; configurable ordering is a future milestone. EQ and compressor follow the original native AuralWeave DSP algorithms, adapted for up to 32 channels.
- A production installer and automated updates.

Windows may refuse loading an unsigned APO. We will **never disable Protected Audio, Secure Boot or driver signature verification** as an installation workaround.

## Per-device Enable AuralWeaveAPO checkbox

Launch **AuralWeaveAPO Settings** from the Windows Start Menu or run:

    .\AuralWeaveAPO-Settings.cmd

Select Line In or another input/output endpoint and choose
**Enable AuralWeaveAPO**. The preference is stored for that exact device,
with OFF as the default, and takes effect when a future, properly attached APO
is initialized. The settings window displays a warning when it is not
attached. The existing Windows **Enable audio enhancements** checkbox is
a separate master switch and is not altered by our program.

This is currently a **separate settings window**, not a checkbox embedded
into Microsoft's original Advanced tab. A device-specific control-panel
property-page extension needs a proper INF and coexistence checks.
See [device toggle implementation and test](docs/DEVICE_TOGGLE.md).

Installed UI files:

    C:\Program Files\AuralWeaveAPO\Settings\AuralWeaveAPO-Settings.cmd

To install/remove only the settings window and Start Menu shortcut:

    .\scripts\install-settings-ui.ps1 -Action Install -Confirm
    .\scripts\install-settings-ui.ps1 -Action Uninstall -Confirm

On Windows 10, the device-specific registry preference was validated with
synthetic audio processed via APOInitSystemEffects2 and an actual Realtek
Line In IMMDevice identity: OFF -> passthrough (1.0x), ON -> gain (2.0x).
No Windows audio endpoint, OEM effect, or active audio stream was changed.

## Build

On Windows x64, with Visual Studio C++ tools and Windows SDK:

    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\build-apo.ps1

Result: build\apo\AuralWeaveAPO.dll, build\apo\AuralWeaveAPOSmoke.exe, build\apo\AuralWeaveAPODspTests.exe, build\apo\AuralWeaveAPORegisteredSmoke.exe and build\apo\AuralWeaveAPOLiveProbe.exe.

Read-only endpoint discovery:

    powershell -NoProfile -File .\scripts\manage-apo.ps1 -Action List

Status:

    powershell -NoProfile -File .\scripts\manage-apo.ps1 -Action Status

Read-only Preflight of a chosen audio device (use an exact InstanceId from List):

    .\scripts\manage-apo.ps1 -Action Preflight -Direction Capture -EndpointId '<instance-id>' -AsJson

Get the current filter configuration:

    .\scripts\manage-apo.ps1 -Action GetFilters -Direction Capture

Configure capture filters (requires elevated PowerShell; no registry changes with -WhatIf):

    .\scripts\manage-apo.ps1 -Action SetFilters -Direction Capture -GainPercent 100 -GateEnabled -GateThresholdDb 55 -EqEnabled -EqBands 3 -EqDb @(0,0,0) -CompressorEnabled -CompressorThresholdDb 18 -CompressorRatioX10 30 -CompressorAttackMs 10 -CompressorReleaseMs 150 -LimiterEnabled -LimiterCeilingDb 1 -Confirm

An **experimental, unsupported registry-based deployment** option exists in scripts/manage-apo.ps1, but must only be used on a backed-up test machine with explicit parameters and administrative confirmation. Please read [APO Deployment and Safety](docs/APO_DEPLOYMENT.md) first. It is *not* a substitute for the proper signed INF deployment path.

## COM-only installation and removal (tested on Windows 10)

An optional elevated installer registers the two APO COM classes with Windows
and copies the DLL to Program Files. **It does not associate the classes with
Line In or any other audio endpoint.** It cannot yet enhance audio received by
Discord, OBS or other applications using their original input device.

    .\scripts\register-com-only.ps1 -Action Status -AsJson
    .\scripts\register-com-only.ps1 -Action Register -Confirm
    .\build\apo\AuralWeaveAPORegisteredSmoke.exe
    .\scripts\register-com-only.ps1 -Action Unregister -Confirm

The registered integration test processes 512 nonzero synthetic float32 stereo
frames through each COM-created APO, without opening any physical device.
Read [COM registration and rollback](docs/COM_REGISTRATION.md) for the exact
validation results, rollback and protected-audio limitations.

## Real input diagnostics (no driver installation)

Double-click **Test-LineIn.cmd** to inspect the detected Line In and attempt a
**2-second** WASAPI capture that runs through the APO COM object in a separate
probe process. The test does not store or play audio, stop other applications,
register APOs or edit Windows device settings. If the device is in exclusive
use, it reports **AUDCLNT_E_DEVICE_IN_USE** instead of interfering with it.

Read-only inspection without opening the source:

    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\test-linein.ps1 -PreflightOnly -AsJson

Build the developer diagnostic ZIP (not an installed driver):

    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\package-diagnostics.ps1

Result: dist\AuralWeaveAPO-Windows-x64-diagnostics.zip. The file is **NOT a signed INF package** and does not enable transparent audio enhancement in Discord or OBS. See [official INF installation design](docs/OFFICIAL_DRIVER_INSTALLATION_PLAN.md) for the remaining blocking work.

## Source layout

- src/AuralWeave.APO: new native Windows APO DLL and COM smoke test.
- scripts/build-apo.ps1: build/test without installing or modifying Windows.
- scripts/manage-apo.ps1: safe device preflight, filter configuration and development-only install/uninstall.
- scripts/test-linein.ps1 and Test-LineIn.cmd: 2-second optional read-only audio capture diagnostic (no samples saved).
- scripts/package-diagnostics.ps1: creates a local unsigned diagnostics archive, not an installable driver.
- scripts/register-com-only.ps1: guarded, reversible COM-only system registration; DOES NOT attach to an audio endpoint.
- scripts/AuralWeaveAPO-Settings.ps1 and AuralWeaveAPO-Settings.cmd: device preferences and separate GUI.
- scripts/install-settings-ui.ps1: reversible Windows Start Menu + Program Files UI installer.
- scripts/test-endpoint-toggle.ps1: synthetic per-device ON/OFF DSP regression test.
- docs/APO_DEPLOYMENT.md: integration architecture, safety boundaries and current release gates.
- Remaining AuralWeave files: original native DSP, desktop UI and project documentation retained for reference and phased refactoring.

## Provenance and license

Copied from funggier/AuralWeave at commit 83536203bafa00921ca60561776645cf6a4fe1ad.
Existing MIT license and third-party notices/licenses are preserved.
No special Microsoft license fee is required to write a user-mode APO; proper deployment and code-signing requirements are a separate matter.

**Hardware test:** Read-only Preflight of Line In (Realtek(R) Audio) on Windows 10 found a pre-existing Composite Endpoint Effect, so the experimental direct Registry method correctly reports ineligible. This driver needs a properly supported/compatible installer path; no live device modification has been performed.

**Real-device test on 28 Nov 2026:** Local Realtek Line In shared capture returned AUDCLNT_E_DEVICE_IN_USE (0x8889000A). A separate two-second capture from VB-Audio CABLE Output fed 378240 silent frames (192 kHz stereo) through the actual APO COM implementation and completed successfully, verifying data-path plumbing but not audible effects or Windows Audio Engine activation. The test session was originally non-elevated but is now elevated; the DLL remains unsigned. COM-only installation and removal have been verified. No Windows endpoint or vendor APO was modified.