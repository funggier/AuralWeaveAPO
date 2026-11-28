# AuralWeaveAPO

**Windows Audio Processing Objects for direct Capture and Render processing.**

This independent, installed-Windows-audio project was copied from [AuralWeave](https://github.com/funggier/AuralWeave). The original AuralWeave repository remains unchanged.

## Windows x64 graphical installer (v0.2.0)

**AuralWeaveAPO-Setup-x64.exe** is a branded Inno Setup wizard using the
original AuralWeave logo and icon. It packages the self-contained Windows
x64 WPF app, with Start Menu shortcuts and an optional Desktop shortcut.
It installs into Program Files by default; no separate .NET installation is
required.

- **Install / upgrade:** run the setup EXE and follow the Windows wizard.
- **Repair:** Start Menu -> AuralWeaveAPO -> Repair AuralWeaveAPO, or
  Programs and Features -> AuralWeaveAPO -> Change/Modify. The
  installer EXE stored under Maintenance reinstalls missing or damaged
  program files without erasing user presets or per-endpoint Filters.
- **Uninstall:** Windows Apps / Programs and Features -> AuralWeaveAPO ->
  Uninstall, or the Start Menu's Uninstall AuralWeaveAPO shortcut.
  Native developer COM-only registration is deliberately a separate
  component, NOT a Windows audio-driver installation, and is preserved.
- **Build:** run scripts/build-installer.ps1 with Inno Setup 6.7+ and
  .NET 8 SDK.

The Windows 10 installation was tested end-to-end with silent install, repair
after deliberately deleting an owned document, uninstall, and reinstall,
verifying that user settings and the separate APO COM DLL remained unchanged.
The installer EXE currently has **no publisher signature**, and does not
attach an APO to Realtek or claim Windows Audio Engine activation.

See [Installer, Repair, Uninstaller documentation](docs/INSTALLER.md).

## Passive Line In signal monitor (no interruption)

While using the original Realtek Line In, you can run a passive level
monitor **without opening a new WASAPI capture stream or restarting audio**:

    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\monitor-linein.ps1 -Seconds 120 -IntervalMs 500

It writes timestamp, endpoint peak meter (dBFS), the audio engine PID,
Windows Audio service state and a possible-silence indicator to a CSV
under build/diagnostics/. It does NOT record raw audio, verify sound quality,
claim a glitch from a silent meter reading or alter the audio device.

To summarize a monitoring session:

    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\summarize-linein-meter.ps1 -AsJson

The initial 18-second run on the Realtek Line In observed 35 valid meter
samples, -26.39 to -13.29 dBFS, no audiodg PID changes, and no meter
silence lasting the configured duration. No actual APO signal-path
attachment is implied.

Details: [Passive Line In Monitoring](docs/LINEIN_MONITOR.md).

**Current after-reboot status:** Running kernel TESTSIGN is ACTIVE, staged DLL/catalog signatures verify, and the read-only driver preflight passes. **No new Windows audio driver has been installed; original Line In is not APO-processed yet.** Continue from [the current post-reboot handoff](docs/HANDOFF_POST_REBOOT_20261128_TH.md). Historical notes below were written before the reboot.

## Local Windows 10 driver test signing

On the authorized test PC, the user configured BCD TESTSIGNING=Yes.
AuralWeaveAPO created a **local RSA3072 self-signed test certificate**
(nonexportable private key in Windows LocalMachine My store, public
trust in Root and TrustedPublisher), and used it to sign staged copies
of the native APO DLL and both Windows 10 driver catalogs.

The DLL and catalogs verify `Valid` locally with SignTool and
Authenticode. The signed files remain **local and gitignored** under
`build/driver/test-signed-win10/`; never publish this test identity.

**Important:** The running kernel's Code Integrity options were
`0x00002001`, which does not include TESTSIGN bit `0x2`.
The user must first reboot for the newly enabled TESTSIGNING BCD
setting to become active. No reboot or driver installation was
performed during active audio monitoring.

Read-only status and preflight:

    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\check-running-testsigning.ps1
    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\preflight-test-driver-install.ps1

Scripts for repeatable signing (authorized local PC only):

    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\sign-test-driver-packages.ps1

See [Test signing, backups, cleanup and limitations](docs/LOCAL_TEST_SIGNING_TH.md).
The signed Windows 10 component/extension INF pair is an *experimental*
deployment candidate; a valid self-signed signature **does not
establish** protected audiodg compatibility or production readiness.

## Physical Realtek Line In: definitive feasibility outcome

AuralWeaveAPO has a real Windows 10 x64 SFX driver-extension **offline
candidate** for the actual Realtek `RtLineInWave_C3` input. The matching
Realtek `RtLineInTopo_C3` retains its original composite endpoint effect.

The candidate uses `0x00010008` (append to composite REG_MULTI_SZ)
and declares only the observed DEFAULT/SPEECH modes; WDK InfVerif and
Inf2Cat verify its *format* with zero errors/warnings. The live Realtek
audio stream has **NOT** been modified. The candidate is **NOT signed**
and must not be installed on active hardware.

Read-only verification:

    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\verify-realtek-sfx-candidate.ps1

**Current outcome:** Native DSP including 192kHz stereo RNNoise is tested,
but the Windows protected audio engine has no associated/signed APO
driver and does not load this DLL. A trusted signing/deployment
channel, Windows 10 component INF validation, safe rollback test device,
and true audiodg.exe + Discord/OBS audio verification are still needed.
SFX cannot promise to process RAW capture streams.

See [Realtek Line In technical conclusion (Thai)](docs/REALTEK_LINEIN_CONCLUSION_TH.md).
A production signed driver installer is intentionally NOT part of the
current desktop Setup EXE.

## Windows Audio Engine status (driver deployment)

The native APO now implements IAudioSystemEffects2 for Windows 10
effect discovery, and advertises Noise Suppression, Equalizer and
Dynamic Range Compression when corresponding stages are configured.
COM factories and all 64-stage native DSP regressions pass.

**The original physical Realtek Line In is still NOT attached to the
Windows Audio Engine.** Its vendor Composite Endpoint Effect must be
preserved and its device-specific extension/component driver package
must be signed. The desktop checkbox stores each endpoint's preferred
state; it does not force-load a DLL into audiodg.exe.

Run the device-specific read-only readiness report:

    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\check-audio-engine.ps1 -AsJson

A **Windows 11 x64 APO component-INF prototype** has passed WDK InfVerif and
Inf2Cat catalog generation, with no errors or warnings. It is unsigned,
does not have an OEM-compatible extension INF and must not be installed
on the user's Windows 10 Realtek hardware. The Windows 10 SoftwareComponent
trial was rejected by the current WDK verifier (class registration rule 2661).
See [driver engineering status](docs/DRIVER_ENGINEERING_STATUS.md).

Build the non-deployable prototype without changing Windows:

    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\build-driver-component.ps1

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
- New separate **AuralWeave-themed WPF desktop app** with Audio Endpoint APO / AuralWeave APO editor pages, per-device Enable checkbox and Back, installed in the Start Menu. ON/OFF is a persistent *preference only* until the APO is associated with the selected endpoint via a supported driver package.

Not implemented/verified yet:
- Actual binding of a supported driver endpoint using an officially signed extension/component INF.
- Capture/render end-to-end signal tests and latency/dropout validation.
- Safe interoperability with all OEM endpoint enhancements.
- The native APO now supports up to 64 ordered, independently enabled instances (including duplicate Gain/Gate/EQ/Compressor/Limiter and RNNoise Standard copied from AuralWeave). RNNoise uses the original Xiph v0.1.1 code and adds approximately 10 ms per instance on mono/stereo streams. A separate VST2/VST3 probe executable has been built, but real-time VST host IPC and signed audio-driver association are NOT completed.
- A signed audio-driver package and automatic updates (the self-contained branded EXE application installer is implemented).

Windows may refuse loading an unsigned APO. We will **never disable Protected Audio, Secure Boot or driver signature verification** as an installation workaround.

## AuralWeave-style desktop application

**The new program is a separate WPF desktop application using the original
AuralWeave window, theme, Filter Card and preset design.** The old Sound Input
and Sound Output routing cards are removed. The main screen is now:

1. **Audio Endpoint APO** — choose any available Windows Capture/Render
   endpoint and click Add.
2. **Enable AuralWeave APO** — list of enrolled endpoints with individual
   enable checkbox, Edit and Remove. Added endpoints disappear from the
   choices; Remove makes them available again.
3. **AuralWeave APO (Edit)** — a separate screen with that device's Filter
   Cards, per-filter settings, movement and presets, and a persistent
   **← Back to Audio Endpoint APO** button. Back automatically saves the
   edited device's independent Filter Chain.

Native APO supports up to 64 repeatable ordered stages: Gain, Noise Gate, EQ 3/5/7,
Compressor, Limiter and original RNNoise Standard, with independent parameters per stage and endpoint.
VST2/VST3 still require an isolated plugin host IPC; the original AuralWeave router
is unchanged. Unsupported preset filters are rejected.

Launch the new installation from Start Menu: **AuralWeaveAPO**, or:

    .\AuralWeaveAPO-Settings.cmd

Installed WPF executable:

    C:\Program Files\AuralWeaveAPO\Settings\AuralWeaveAPO.exe

Build a relocatable WPF application (requires .NET 8 SDK):

    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\build-apo-ui.ps1

Recommended installed application: use **AuralWeaveAPO-Setup-x64.exe** for
install, upgrade, Repair and Uninstall. The older
scripts/install-settings-ui.ps1 is a legacy developer-only installer and
should not be used on top of an Inno Setup-managed installation.

**Important:** Add/Enable are saved preferences only until a supported, signed
driver extension and APO component attach to the endpoint. The program does
not edit OEM effects or Windows' separate "Enable audio enhancements"
checkbox. This is not an arbitrary checkbox injected into Windows' built-in
Advanced tab.

See [Desktop UI, per-device Filters, tests](docs/DESKTOP_UI.md) and
[Device toggle design](docs/DEVICE_TOGGLE.md).

## Expanded original AuralWeave Filter Chain

The APO now has a versioned native registry schema with up to 64 ordered,
independent Filter instances, including duplicates. Native stages supported:
Gain, Noise Gate, Limiter, EQ 3/5/7 Band, Compressor and built-in RNNoise
Standard (v0.1.1). The WPF editor adds/removes/moves repeat instances and
stores each endpoint's distinct state.

The original native AuralWeave RNNoise implementation and resampler are
compiled into the APO, not simulated. 64-slot registry round-trips, the
native DSP graph and a COM integration test using an actual selected Windows
capture endpoint (without opening its stream) all pass.

The separate **AuralWeaveAPOVstHost.exe** uses the original native VST2/VST3
loaders in a **different process from audiodg.exe** and refuses to execute
third-party plugins under an elevated administrator token. It is currently a
development probe, **not** a live audio path. Actual VST audio processing
through the selected Windows audio endpoint is still not available; secure
out-of-process IPC, bounded latency and driver signing/association are needed.

See [Filter parity and deployment status](docs/FILTER_PARITY_AND_DEPLOYMENT.md)
and [VST host progress](docs/VST_HOST.md).

## Windows notification area (System Tray)

AuralWeaveAPO now displays its own icon in the Windows notification area
(the ^ hidden-icons panel near the clock) **while the desktop application is
running**. It uses the same AuralWeave icon as the application.

- **Minimize** or **X**: hides the WPF window into the tray; the desktop process
  stays running. Window settings are saved before hiding through X.
- **Double-click the tray icon**: opens/restores AuralWeaveAPO.
- **Right-click the tray icon**: Open AuralWeaveAPO / Minimize to tray /
  Exit AuralWeaveAPO. Exit saves Filters, disposes the icon, and terminates
  only the desktop settings process.
- Windows Explorer decides whether the icon stays in the overflow or the
  visible corner. Users can pin it through Windows taskbar notification
  settings. It is not configured to auto-start when Windows boots.

The Windows Audio Engine APO (when eventually attached to an endpoint through
a signed driver) is separate from this UI process. Tray presence does **not**
mean sound effects are active, and exiting the desktop UI does not uninstall
the APO or the audio driver.

Run the on-machine minimize/restore/X/exit regression test:

    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\test-tray.ps1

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
- src/AuralWeaveAPO.Desktop: new WPF window, Endpoint list, native DSP Filter editor, presets and Back navigation; AuralWeaveAPO-Settings.cmd starts the new executable.
- scripts/AuralWeaveAPO-Settings.ps1: older WinForms compatibility tool (not installed by default).
- scripts/build-apo-ui.ps1: build and self-test the standalone WPF GUI.
- scripts/install-settings-ui.ps1: reversible Windows Start Menu + Program Files WPF UI installer.
- scripts/test-endpoint-toggle.ps1: synthetic per-device ON/OFF DSP regression test.
- docs/APO_DEPLOYMENT.md: integration architecture, safety boundaries and current release gates.
- Remaining AuralWeave files: original native DSP, desktop UI and project documentation retained for reference and phased refactoring.

## Provenance and license

Copied from funggier/AuralWeave at commit 83536203bafa00921ca60561776645cf6a4fe1ad.
Existing MIT license and third-party notices/licenses are preserved.
No special Microsoft license fee is required to write a user-mode APO; proper deployment and code-signing requirements are a separate matter.

**Hardware test:** Read-only Preflight of Line In (Realtek(R) Audio) on Windows 10 found a pre-existing Composite Endpoint Effect, so the experimental direct Registry method correctly reports ineligible. This driver needs a properly supported/compatible installer path; no live device modification has been performed.

**Real-device test on 28 Nov 2026:** Local Realtek Line In shared capture returned AUDCLNT_E_DEVICE_IN_USE (0x8889000A). A separate two-second capture from VB-Audio CABLE Output fed 378240 silent frames (192 kHz stereo) through the actual APO COM implementation and completed successfully, verifying data-path plumbing but not audible effects or Windows Audio Engine activation. The test session was originally non-elevated but is now elevated; the DLL remains unsigned. COM-only installation and removal have been verified. No Windows endpoint or vendor APO was modified.