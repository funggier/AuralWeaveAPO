# Enable AuralWeaveAPO: per-device checkbox (Windows 10/11)

## What is installed today

The old WinForms **AuralWeaveAPO - Device Properties** dialog was replaced in
Start Menu by the new **AuralWeaveAPO** WPF program using the original AuralWeave
theme. It has an **Audio Endpoint APO** page (Add / Enable / Remove / Edit) and a
separate **AuralWeave APO** Filter editor with **Back to Audio Endpoint APO**.
See [DESKTOP_UI.md](DESKTOP_UI.md) for the current window and navigation.

It includes a device dropdown, **Enable AuralWeaveAPO** checkbox, Apply/Close
buttons, current device status, OEM-effect status, and a button to launch the
standard Windows Sound Properties.

This is a **separate Settings window**, not an extension within the built-in
Windows Line In Properties -> Advanced tab. Windows does not offer a public
API that directly appends arbitrary checkboxes to its stock Advanced tab.

The Windows audio endpoint provides a documented
PKEY_AudioEndpoint_ControlPanelPageProvider property for specifying a vendor
property page provider via the audio driver. Future supported integration may
add a separate "AuralWeaveAPO" tab to mmsys.cpl, but must not overwrite the
Realtek driver configuration or existing OEM page provider. Such association
must be delivered through a compatible signed extension INF. Do not mutate
MMDevices endpoint Properties directly to force it.

## What the checkbox means

The checkbox stores an ON/OFF preference for the **selected exact endpoint**
under HKLM\SOFTWARE\AuralWeaveAPO\Endpoints\{MMDevice-GUID}.
The key stores a REG_SZ EndpointId (full SWD\MMDEVAPI\...) and REG_DWORD
Enabled (0 or 1). Saving may require Administrator UAC.

The native APO reads the preference in Initialize when Windows provides an
APOInitSystemEffects2+ device collection. It queries the last IMMDevice
representing the endpoint, validates the complete identity, and reads the
per-device state. OFF bypasses the DSP chain; ON runs the DSP chain. The
real-time APOProcess callback has no registry access, allocation, or blocking.
Changing a preference on disk takes effect when a new APO instance starts,
not necessarily instantly in an already-open audio session.

**OFF is the safe default** when no matching preference or endpoint identity
is available. The controls must not apply a shared global enable flag to
unrelated microphones/speakers.

## Limitation: not audio engine activated yet

As of November 28, 2026, only the COM DLL is registered; there is **no
supported signed driver extension + component INF binding it to Realtek Line
In**. Setting Enable AuralWeaveAPO ON now saves the preference but does not
process any Discord/OBS input. The settings window clearly displays this.

The existing Windows **Enable audio enhancements** checkbox (seen on the
Advanced tab) is a *separate global master switch*. If it is OFF, Windows can
bypass all system audio effects, including an APO installed later. The
program does not silently toggle this Windows setting or touch OEM effects.

## Test evidence

On the user's Windows 10 Realtek Line In, selecting OFF during a synthetic
48 kHz stereo APOInitSystemEffects2 initialization yielded passthrough:
factor 1.0. Selecting ON with a temporary test gain of 200% yielded factor
2.0. The temporary global gain setting was restored, and the device's
preference was left OFF. Both tests used the actual IMMDevice ID in a local
mock device collection but did not open the live audio stream or modify
Realtek's Composite Endpoint Effect registration.

## Commands

Open GUI from the project folder:
    .\AuralWeaveAPO-Settings.cmd
    .\build\desktop\AuralWeaveAPO.exe

Read a device preference without changing any settings:
    .\scripts\AuralWeaveAPO-Settings.ps1 -DeviceId '<exact-device-id>' -GetStatus

Set a device preference (admin elevation required):
    .\scripts\AuralWeaveAPO-Settings.ps1 -DeviceId '<exact-device-id>' -SetEnabled On
    .\scripts\AuralWeaveAPO-Settings.ps1 -DeviceId '<exact-device-id>' -SetEnabled Off

Run synthetic ON/OFF test (requires elevated PowerShell):
    .\scripts\test-endpoint-toggle.ps1 -DeviceId '<exact-capture-device-id>'

Install a separate Start Menu settings window (admin elevation required):
    .\scripts\install-settings-ui.ps1 -Action Install -Confirm

Remove only the settings window and Start Menu shortcut:
    .\scripts\install-settings-ui.ps1 -Action Uninstall -Confirm

This Settings UI installer does NOT install/attach an APO driver, reset audio
devices, replace OEM property pages, restart Windows Audio, or disable
Protected Audio / Secure Boot.

**Note (latest UI):** The new WPF application is installed at `C:\Program Files\AuralWeaveAPO\Settings\AuralWeaveAPO.exe`. Its Add/Remove actions manage only registry preferences under AuralWeaveAPO, never the actual Windows sound device. Filter snapshots (Gain, Gate, EQ, Compressor, Limiter) and execution order are saved individually for each endpoint; pressing Back saves the edited endpoint. `scripts/AuralWeaveAPO-Settings.ps1` remains available only for compatibility with older operations.
