# AuralWeaveAPO desktop — Audio Endpoint APO and per-device Filter Editor

## UI

AuralWeaveAPO uses the existing AuralWeave WPF dark/graphite theme and custom
window frame, built as an independent desktop executable:
**build/desktop/AuralWeaveAPO.exe** (Windows 10/11 x64, .NET 8 Desktop Runtime).

The original AuralWeave router application and repository are unchanged.

### 01 — Audio Endpoint APO

Choose an active Windows Capture or Render endpoint and click **+ Add**.
Only available, not-yet-added devices appear in the dropdown.

The **Enable AuralWeave APO** list shows every enrolled endpoint with:
- its physical Windows name and Capture/Render type
- connection status and filter count
- an **Enable AuralWeave APO** checkbox saved independently per endpoint
- **Edit** to configure this specific device
- **Remove** to erase only this device's AuralWeaveAPO preference/filter
  configuration and return it to the dropdown (Windows device remains untouched)

Add initially stores Enabled=OFF; enabling is a separate user action. Once
enabled, this is still a *preference*: audio processing does not become active
until Windows Audio Engine is correctly associated with the signed APO. This
status is deliberately explicit in the UI.

### 02 — AuralWeave APO (Edit)

Press **Edit** on a row to swap to the device-specific Filter editor.

A large **Back to Audio Endpoint APO** button always returns to page 01,
saving this device's Filters before leaving. The **SAVE FILTERS** button saves
without navigating. Closing the program from the editor also saves.

The editor includes Filter Cards (add, enable/disable, expand/collapse, remove,
move up/down) with the original AuralWeave-style sliders and Filter Presets:
Save, Load, Import and Export in the existing .awfilter format. Unsupported
RNNoise Standard from imported AuralWeave presets is supported. VST and reserved
PitchShift filters are rejected until a safely isolated VST audio path exists.

Current native APO filter types:
- Gain, 0–400%
- Noise Gate, threshold -80 to 0 dBFS
- EQ 3/5/7 Band, -12 to +12 dB per band
- Compressor with threshold, ratio, attack, release, makeup
- Limiter, ceiling -24 to 0 dBFS
- Original AuralWeave RNNoise Standard, for mono/stereo, ~10 ms frame delay

The APO runtime now supports **up to 64 independent native Filter instances**
per endpoint. Gain, Gate, EQ, Compressor, Limiter and RNNoise Standard may
repeat in any order, and enabled flags and parameters persist separately.
Third-party VST2/VST3 are not yet connected to audio processing: the external
VST host probe exists but the safe real-time IPC bridge does not.

## Persistence and privacy

The Windows admin-elevated application stores device-specific state ONLY in
HKLM\SOFTWARE\AuralWeaveAPO\Endpoints\{endpoint-guid}:
- exact EndpointId
- DisplayName / Direction
- Enabled (0/1)
- FilterChainJson (UI state, per device)
- GainPercent, GateEnabled/Threshold, EQ settings, Compressor settings,
  Limiter settings and Stage0Kind through Stage4Kind (native DSP snapshot)

The native Windows APO reads these values when a new APOInitSystemEffects2
instance is initialized. It binds to the exact endpoint ID and never uses
another device's filters. APOProcess itself remains real-time-safe and avoids
registry I/O, memory allocations and file access.

The application does NOT modify any OEM MMDevice\FxProperties, override
Realtek Composite Effects, disable Windows audio protection or restart
audio services.

The appearance theme and .awfilter presets stay relative to the executable
in settings/ and presets/filters/ for portability. Uninstall of the Settings
UI preserves those user files and the per-device registry state.

## Build, run, install

Run locally from repository:

    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\build-apo-ui.ps1
    .\build\desktop\AuralWeaveAPO.exe

Build all native APO objects separately:

    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\build-apo.ps1

Install desktop GUI into Program Files and Windows Start Menu (elevated):

    .\scripts\install-settings-ui.ps1 -Action Install -Confirm

Installed path:

    C:\Program Files\AuralWeaveAPO\Settings\AuralWeaveAPO.exe

Uninstall only the UI (user presets & APO COM left untouched):

    .\scripts\install-settings-ui.ps1 -Action Uninstall -Confirm

The bundled WinForms settings tool is retained as a legacy script for
compatibility, but the Start Menu now runs the new native-style WPF executable.

## Tests performed on Windows 10 Pro 22H2

- WPF application builds cleanly with 0 compiler errors and 0 warnings.
- Enumerated 39 MMDevice endpoints from the real Windows Core Audio API.
- Created TWO fake MMDevice identifiers (never opening a real audio device):
  one Capture and one Render.
- Saved different filters and order, reloaded them and confirmed distinct
  per-device native registry snapshots.
- Modified one Capture setting and confirmed Render was unchanged.
- Ran WPF Edit -> Back -> Edit other endpoint -> Back, verifying that Back
  saves and switches between the correct per-device profiles.
- Removed a fake endpoint and confirmed the other remained intact.
- Tested Native C++ five-stage order: moving Gain after Limiter changes
  synthetic DSP output in the expected way; existing DSP tests all pass.
- Installed the new WPF GUI and Start Menu shortcut on Windows 10, opened
  the actual window, used UI Automation to press Edit and Back, then closed it.
- Protected Realtek Line In's Composite Endpoint Effect was never changed.

All fake test registry keys are removed in a finally block. No live Line In
capture, audiodg.exe injection, or signed INF installation was performed.
COM-only DLL registration remains installed but is not associated with Line In.

## Windows System Tray / notification-area support

The app now creates a notification-area icon using the same native .ico
as the main WPF window. The icon is managed by the desktop settings process,
not by audiodg.exe or the installed APO DLL.

- Minimize: hides the app to the system tray; desktop process remains alive.
- X or Alt+F4: saves the edited endpoint's Filters and hides to the tray.
- Double-click the tray icon: opens/restores the WPF window with the previous
  page and per-device editor state intact.
- Right-click: **Open AuralWeaveAPO**, **Minimize to tray**, and
  **Exit AuralWeaveAPO**.
- Exit: saves pending settings, disposes NotifyIcon (preventing a stale
  Windows Explorer icon) and terminates the desktop settings process.
- During Windows sign-out/shutdown the application does not prevent closing
  by hiding to the tray.

The icon is visible while the settings application is running, even if its
main window is hidden. The hidden-icons overflow versus visible taskbar corner
placement is determined by Windows taskbar settings, not the application.
The program does not configure boot-time startup without explicit user action.

These controls do NOT enable, disable, or validate actual DSP processing by
audiodg.exe: system audio APO attachment remains pending a compatible,
signed driver INF. The desktop process may exit without uninstalling APOs.

Test on Windows 10:

    .\scripts\test-tray.ps1

The test starts the actual desktop executable, verifies icon registration,
minimize-to-tray, restoration, close-to-tray and restoration again, and exits
by the same path as the tray Exit menu. No live audio capture is performed.

## Native Filter Chain V2 regression

All 64 ordered stage records (including an actual RNNoise entry) now persist to
endpoint-scoped registry settings and round-trip in WPF. C++ tests exercise
multi-stage duplication, order, bypass, 32-channel processing and original
Xiph RNNoise on stereo buffers. A second test uses an actual VB-Audio capture
MMDevice ID to have the registered COM APO read a temporary schema-v2
configuration. Duplicate Gain produces 3.0x, one bypassed stage produces
1.5x, and disabled endpoint produces 1.0x. Temporary test preferences were
deleted. **No live WASAPI stream or audiodg.exe processing is implied.**
