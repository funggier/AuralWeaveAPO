# Official Windows APO installation plan

Status: DESIGN / BLOCKED FOR PRODUCTION. This is NOT currently an installable driver. Do not disable Protected Audio, Secure Boot, or driver-signature enforcement.

## Why registering the DLL is insufficient

Microsoft's componentized APO architecture needs (1) an extension INF associated with the hardware audio driver and creating a PnP child component, and (2) an APO component INF installing the DLL and COM/AudioEngine metadata for that component. On Windows 10 the APO INF setup class must be SoftwareComponent (ClassGuid {5c4c3332-344d-483c-8739-259e934c9cc8}); on Windows 11 it must be AudioProcessingObject (ClassGuid {5989fce8-9cd0-467d-8a6a-5419e31529d4}). Windows shipping labels need separate OS targeting.

The Microsoft SysVAD sample has two useful references named ComponentizedAudioSampleExtension.inx and ComponentizedApoSample.inx. These examples CANNOT be copied directly onto arbitrary Realtek hardware because the topology, effect association and device identifiers differ.

## Work required

1. Validate the native COM interfaces. The APO_REG_PROPERTIES interface list MUST include IAudioProcessingObject (rather than IAudioSystemEffects), although QueryInterface must also support IAudioSystemEffects. Test both Capture and Render classes, and ensure no manifest / other restricted APIs are embedded.
2. Identify the physical audio driver and interface association. The selected Realtek Line In uses a hardware-specific HDAUDIO parent. Do not target all generic HDAUDIO endpoints.
3. Preserve the OEM effect chain. Realtek Line In already declares PKEY_CompositeFX_EndpointEffectClsid (index 15) with RtkRecEFX from Realtek's signed DriverStore package. Legacy index 7 must not be written on top, and editing the composite MULTI_SZ in the endpoint registry is not an officially supported deployment method.
4. Implement Windows 10 and Windows 11 component INF variants with correct class GUID, DriverStore copy, COM registrations in HKR Classes, audio-engine APO registrations, signed catalog, and matching device-specific extension INF.
5. Verify that the extension INF creates a PnP child associated with the correct audio topology and preserves all vendor mode and stream effects.
6. Obtain signing / packaging approval through the relevant Microsoft Hardware Developer Program process. A local unsigned build is not sufficient for Windows protected audio.
7. Build an installer with UAC, effect audit, backups, rollback and uninstaller. Do not silently interrupt active audio clients or restart Windows Audio.
8. Validate actual audiodg activation, successful LockForProcess, nonzero input and DSP output, latency/dropouts and coexistence with the original Line In name in Discord/OBS.

## Actual PC results, 28 November 2026

- Windows 10 Pro 22H2 build 19045.
- Realtek Line In: driver 6.0.9879.1, oem42.inf; driver signed by Microsoft Windows Hardware Compatibility Publisher.
- Existing endpoint effect: Realtek RtkRecEFX from Realtek's package, preserved.
- AuralWeaveAPO.dll is currently unsigned; local connector shell is not elevated.
- A real shared WASAPI capture attempt from Line In returned 0x8889000A (AUDCLNT_E_DEVICE_IN_USE). No other application was closed.
- Alternative VB-Audio CABLE Output captured 192000 Hz stereo for two seconds and processed 197 packets (378240 frames) through AuralWeaveAPO COM in an external diagnostic process. All data was zero amplitude. This verifies the data path but does NOT prove audible filtering or in-engine installation.
- No real Windows audio endpoint, vendor driver, registry effects, services, or protection settings were modified.

## Available tests

- scripts/build-apo.ps1: compiles DLL and runs COM/DSP tests.
- scripts/test-linein.ps1 -PreflightOnly: device-specific read-only audit.
- scripts/test-linein.ps1: optional two-second live capture and APO COM processing with zero audio recording, saving, or playback.
- Test-LineIn.cmd: double-clickable diagnostic entrypoint.
- scripts/package-diagnostics.ps1: developer ZIP, explicitly NOT a driver installer.

## References

https://learn.microsoft.com/en-us/windows-hardware/drivers/audio/implementing-audio-processing-objects
https://learn.microsoft.com/en-us/windows-hardware/drivers/dashboard/deploying-audio-processing-objects
https://learn.microsoft.com/en-us/windows-hardware/drivers/audio/pkey-compositefx-endpointeffectclsid
https://github.com/microsoft/Windows-driver-samples/tree/main/audio/sysvad

## Device property checkbox / Windows UI integration

On Windows 10, the user's stock Line In Properties > Advanced page is owned by
Windows (mmsys.cpl). The APO DLL itself cannot append arbitrary checkboxes to
this built-in Advanced tab. Windows documents the device-specific property
PKEY_AudioEndpoint_ControlPanelPageProvider, set by the audio device driver
INF, which identifies a custom provider for device property pages. A supported
driver-specific implementation could show an additional AuralWeaveAPO property
page/tab in the same sound Properties dialog, instead of modifying Advanced.

The inspected Realtek Line In currently has no endpoint-level
PKEY_AudioEndpoint_ControlPanelPageProvider value in its Properties key. That
does NOT authorize editing it manually. The future signed extension package
must be checked for Realtek driver interaction and other page providers before
the system-level property page is installed.

Until then, AuralWeaveAPO includes its own Windows **Device Properties**
dialog with an "Enable AuralWeaveAPO" checkbox, per-device persistent settings
and a Windows Sound Properties shortcut. The checkbox defaults to OFF; it is
only a preference until the APO is attached to that endpoint. It does not
change PKEY_AudioEndpoint_Disable_SysFx, which is Windows' independent
"Enable audio enhancements" master toggle visible on the user's screenshot.
See DEVICE_TOGGLE.md.

## Updated GUI

AuralWeaveAPO now includes a native-style WPF application reusing the original AuralWeave window and theme. The **Audio Endpoint APO** page enables selecting and managing distinct input/output endpoint preferences, and **Edit** switches to a separate **AuralWeave APO** Filter editor with **Back to Audio Endpoint APO**. Each endpoint has its own native DSP filter configuration, including reorderable stages. This does not replace driver-specific INF association or Microsoft audio engine activation requirements. See DESKTOP_UI.md.
