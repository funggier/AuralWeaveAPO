# AuralWeaveAPO

**Windows Audio Processing Objects for direct Capture and Render processing.**

This independent, installed-Windows-audio project was copied from [AuralWeave](https://github.com/funggier/AuralWeave). The original AuralWeave repository remains unchanged.

## Signal paths

- **Capture:** Line In / Microphone -> Windows Capture APO -> Discord, OBS or any compatible application selecting the **same original input device**.
- **Render:** application audio -> Windows Render APO -> original speaker or headphone device.

Once deployed to a supported endpoint, this requires **no virtual microphone, virtual driver, or WASAPI relay**.

## Current state

**Native APO prototype compiled and offline COM smoke-tested; actual Windows audio endpoint activation has NOT been verified.** It is not yet a finished installer/product.

Implemented:
- Separate 64-bit COM Capture and Render APO classes and GUIDs.
- IAudioSystemEffects plus Windows Audio Processing Object interfaces.
- Float32 passthrough and gain (0–400%); no extra buffering, no blocking code on the real-time processing path.
- Build script, local smoke test, and explicit experimental per-endpoint install/uninstall manager.

Not implemented/verified yet:
- Actual binding of a supported driver endpoint using an officially signed extension/component INF.
- Capture/render end-to-end signal tests and latency/dropout validation.
- Safe interoperability with all OEM endpoint enhancements.
- Integrating the full AuralWeave native RNNoise/EQ/VST filter chain into audiodg.exe (source is present but not connected).
- A production installer and automated updates.

Windows may refuse loading an unsigned APO. We will **never disable Protected Audio, Secure Boot or driver signature verification** as an installation workaround.

## Build

On Windows x64, with Visual Studio C++ tools and Windows SDK:

    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\build-apo.ps1

Result: build\apo\AuralWeaveAPO.dll and build\apo\AuralWeaveAPOSmoke.exe.

Read-only endpoint discovery:

    powershell -NoProfile -File .\scripts\manage-apo.ps1 -Action List

Status:

    powershell -NoProfile -File .\scripts\manage-apo.ps1 -Action Status

An **experimental, unsupported registry-based deployment** option exists in scripts/manage-apo.ps1, but must only be used on a backed-up test machine with explicit parameters and administrative confirmation. Please read [APO Deployment and Safety](docs/APO_DEPLOYMENT.md) first. It is *not* a substitute for the proper signed INF deployment path.

## Source layout

- src/AuralWeave.APO: new native Windows APO DLL and COM smoke test.
- scripts/build-apo.ps1: build/test without installing or modifying Windows.
- scripts/manage-apo.ps1: device discovery, gain settings and development-only install/uninstall.
- docs/APO_DEPLOYMENT.md: integration architecture, safety boundaries and current release gates.
- Remaining AuralWeave files: original native DSP, desktop UI and project documentation retained for reference and phased refactoring.

## Provenance and license

Copied from funggier/AuralWeave at commit 83536203bafa00921ca60561776645cf6a4fe1ad.
Existing MIT license and third-party notices/licenses are preserved.
No special Microsoft license fee is required to write a user-mode APO; proper deployment and code-signing requirements are a separate matter.
