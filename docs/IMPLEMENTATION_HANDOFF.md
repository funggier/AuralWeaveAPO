# CURRENT HANDOFF — POST-REBOOT 28 NOV 2026

**Read [HANDOFF_POST_REBOOT_20261128_TH.md](HANDOFF_POST_REBOOT_20261128_TH.md) first.** Test Mode is ACTIVE after the user's reboot. Test signatures and backups are verified. The remainder of this document is chronological history and contains superseded pre-reboot observations.

---

# AuralWeaveAPO implementation handoff — 2026-11-28

## User goal

Keep the *original physical Line In / Mic / output* endpoint in Discord/OBS,
while native AuralWeave filters process that signal via Windows Audio Engine APO.
Use independent filters per endpoint, all original AuralWeave functionality,
and WPF desktop with Audio Endpoint APO + Edit/Back page, notification tray.

Original completed repository: T:\Space\Projects\ProjectsProgram\AuralWeave
APO repository: T:\Space\Projects\ProjectsProgram\AuralWeaveAPO
GitHub: funggier/AuralWeaveAPO

## Repository work just completed

- Native C++ APO chain refactored into ApoFilterGraph.hpp/.cpp:
  64 independent ordered slots with duplicate native filter instances.
- Original AuralWeave Native rnnoise_processor.cpp + audio_resampler.cpp
  and pinned Xiph RNNoise sources linked into APO; processing tested.
  RNNoise runs mono/stereo (10ms per stage), bypassed for 3+ channels.
- C# EndpointApoStore stores StageSchemaVersion=2, StageCount 0-64,
  per-slot Kind/Enabled/parameters, and supports duplicate filters.
  APO Initialize reads this by exact MMDevice endpoint ID.
- GUI supports original native Gain, Gate, EQ 3/5/7, Compressor,
  Limiter, RNNoise, up to 64 in any order, plus .awfilter presets.
- Native tests: AuralWeaveAPOGraphTests.exe, APO DSP tests, COM smoke.
- WPF tests: headless selftest with two synthetic capture/render
  endpoints and 64 persisted slots; they are removed automatically.
- Critical COM integration test:
  scripts/test-apo-schema-v2.ps1 -EndpointId
  'SWD\MMDEVAPI\{0.0.1.00000000}.{CF50EA3A-EA10-42F4-91ED-35973D7D3BD5}'
  Uses VB-Cable (never opens audio stream) and temporary HKLM preferences,
  passes duplicate Gain x3, disabled slot x1.5, endpoint OFF x1,
  and deletes temporary keys.
- Registered COM DLL in Program Files was upgraded to current graph build
  and smoke-tested; Realtek effect registry was unchanged.
- Separate AuralWeaveAPOVstHost.exe built directly from original
  AuralWeave VST2/VST3 native source. It refuses third-party plugin loads
  from an elevated process. Only no-plugin --info and elevated-block tests
  performed, no third-party VST processing confirmed yet.
- New desktop ZIP and diagnostics ZIP created locally, include RNNoise
  COPYING and VST3 SDK LICENSE.txt, plus host/docs.

## IMPORTANT: Not yet usable as the original endpoint Windows APO

- Current DLL only COM registered globally; real audiodg.exe activation
  is NOT validated and no supported signed INF connects it to Realtek.
- User's Windows 10 Realtek Line In physical driver ID:
  HDAUDIO\FUNC_01&VEN_10EC&DEV_0897&SUBSYS_18491897&REV_1004
  oem42.inf; driver 6.0.9879.1; RtkRecEFX OEM composite effect.
- Previous real Line In shared WASAPI capture was blocked by
  AUDCLNT_E_DEVICE_IN_USE. Do not stop applications or change Exclusive
  Mode without suitable reason.
- Unsigned user-mode DLL cannot be treated as universally loadable in
  protected audiodg.exe. Administrator rights alone are insufficient.
- Microsoft-supported componentized driver setup uses per-driver
  signed extension INF + Win10 SoftwareComponent APO component INF,
  and Win11 AudioProcessingObject INF. Need Realtek KS topology and
  non-destructive OEM coexistence. NO INF was force-installed.
- External VST plugins cannot be put inside audiodg.exe safely; requires
  isolated host and bounded no-blocking realtime IPC; not implemented.
- Original FilterKind.PitchShift is reserved and has no working original
  native implementation.
- Current Windows audio output is still unmodified; do NOT claim
  processed Line In works in Discord/OBS.
- Existing AuralWeaveAPO tray process may be running (prior PID 11116),
  so the updated WPF executable has NOT been installed over an active
  process. After the user exits via System Tray > Exit AuralWeaveAPO:
      scripts\install-settings-ui.ps1 -Action Uninstall -Confirm:$false
      scripts\install-settings-ui.ps1 -Action Install -Confirm:$false
  Install uses packaged build\desktop and preserves user settings.
  The newly built WPF binary is already at build\desktop\AuralWeaveAPO.exe.
- Original AuralWeave repository remains unchanged.

## Tests / commands

From AuralWeaveAPO repo:
  powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\build-apo.ps1
  powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\build-apo-ui.ps1
  powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\build-vst-host.ps1
  powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\package-desktop.ps1
  .\scripts\register-com-only.ps1 -Action Status -AsJson
  .\scripts\test-tray.ps1
  .\build\apo\AuralWeaveAPOVstHost.exe --info

## Prioritized continuation

1. Review these changes and CI for x64. Confirm installed DLL hash and
   Realtek OEM composite effect unchanged.
2. Determine a Microsoft-supported signed per-Realtek hardware extension
   and component INF and a suitable safe test machine.
3. Validate audiodg LockForProcess and non-silent Line In -> Discord/OBS.
4. Finish isolated VST2/VST3 host with bounded shared-memory IPC,
   limited privileges, plugin state and editor synchronization.
5. Finish production-quality installer, rollback and proper x64 portable
   program package; do not change original AuralWeave.

## New Windows EXE installer, Repair and Uninstaller (2026-11-28)

- Inno Setup v6.7.1 installed as build dependency, compiler at
  C:\Program Files (x86)\Inno Setup 6\ISCC.exe.
- Official branded wizard source: installer/AuralWeaveAPO.iss, original
  AuralWeave icon and generated large/small Wizard artwork.
- Build using scripts/build-installer.ps1. Setup EXE output:
  dist/AuralWeaveAPO-Setup-x64.exe, self-contained .NET 8 Windows x64.
- Version 0.2.0, Inno fixed AppId. Windows Add/Remove Programs registration
  includes ModifyPath invoking the cached graphical installer /REPAIR=1.
- Start Menu includes launch, Repair, Uninstall. Optional desktop shortcut.
- Legacy program was stopped and removed using its OWN ownership-aware
  uninstall script after backing up settings and exporting endpoint registry.
- Inno Setup installed successfully on test Windows 10 Pro, preserving
  existing appearance.json and separate COM-only APO DLL.
- Real repair performed via cached Maintenance setup: removed one
  setup-owned document, then repaired it, confirmed hashes of user settings
  and the experimental COM DLL did not change.
- Real uninstaller test: successfully removed app files, maintenance
  installer, and Windows uninstall registry; retained user settings and
  independent COM DLL.
- Reinstalled from setup EXE, verified Repair and Uninstaller present.
- Installer GUI opened and brand logo visible; cancelled without
  uninstalling the installed app.
- The installer is currently UNSIGNED (Authenticode NotSigned), does NOT
  install signed audio-driver INF and does not activate audiodg.exe APO.
- Use docs/INSTALLER.md for operation and future updates; do not use legacy
  scripts/install-settings-ui.ps1 over a managed Inno Setup installation.

## 2026-11-28 follow-up: prepare native Windows processing activation

- Original Realtek driver and FX properties inspected read-only again:
  driver oem42.inf 6.0.9879.1, Capture Line In has vendor Composite EFX.
- Certificate stores inspected for Code Signing private key: none present.
- C++ EndpointApo now also supports Windows 10 IAudioSystemEffects2 and
  dynamically reports Noise Suppression / Equalizer / DRC types from the
  enabled graph at initialization. QI and GetEffectsList tests pass.
- Rebuilt and re-registered COM-only DLL, tested Capture/Render DSP with
  nonzero synthetic audio and VB-CABLE endpoint schema-v2 preference,
  including gain x3, disabled stage x1.5, all effects disabled x1.
  Test settings removed.
- New Windows 11 AudioProcessingObject component INF prototype at
  drivers/win11/AuralWeaveAPOComponent.inf. Staged with DLL; WDK
  InfVerif /w PASS, Inf2Cat /os:10_CO_X64 PASS (no warnings).
  Generated catalog and DLL are unsigned; NO extension INF/driver installed.
- Windows 10 SoftwareComponent INF trial with HKR AudioEngine properties
  failed current WDK verification rule 2661 (requires
  AudioProcessingObject class). This remains unresolved for W10 target.
- Readiness command scripts/check-audio-engine.ps1 -AsJson reports
  CaptureComponentInstalled=false, unsigned DLL, no eligible certificate,
  no audio-engine association, Realtek EFX preserved.
- Two-second Realtek Line In shared capture attempt remained blocked by
  AUDCLNT_E_DEVICE_IN_USE; test did not stop other apps or save samples.
- The original physical Line In does NOT yet process audio via AuralWeaveAPO.
  This must NOT be advertised as fully working or routed into Discord/OBS.
- Current installer v0.2.0 remains a Desktop UI installer, not a signed
  Windows audio driver installer; do not include the unsigned prototype.
- Next required: Realtek-compatible signed per-interface extension INF,
  valid Windows 10 APO component INF, code-signing, safe spare-device
  validation and runtime audiodg verification. Do NOT overwrite OEM EFX.

## 2026-11-28: Active-audio-safe development pass

User currently has the original Realtek Line In in use and is
listening for sound interruptions. DO NOT stop/restart Audiosrv,
AudioEndpointBuilder, audiodg.exe, Realtek drivers, OBS/Discord or
the running AuralWeaveAPO UI unless explicitly authorized.

- Existing audio service stable, audiodg.exe PID 7164, app PID 17880
  while beginning this pass.
- Inspected actual signed Realtek oem43.inf (Realtek Audio Effects
  Component): Windows 10 SoftwareComponent and HKCR APO registration.
- New Windows 10 APO component INF source matching this legacy approach;
  staged and passed Inf2Cat /os:10_VB_X64 with no warnings.
- Modern WDK InfVerif /w flags HKCR under SoftwareComponent, including
  in the already-installed Realtek oem43.inf. Do NOT misreport current
  verifier as passing for our Win10 APO component.
- Device-specific Realtek 0897 Extension INF scaffold with
  AddComponent only; passes modern InfVerif /w + Inf2Cat for Windows 10.
  NOT a working audio effect (no vendor-preserving Fx association).
- Both Win10 catalogs unsigned and never installed.
  Build script: scripts/build-win10-driver-prototypes.ps1.
- Implemented passive native IAudioMeterInformation observer plus
  audiodg PID/Audiosrv read-only status. No audio streams acquired.
  Runs from scripts/monitor-linein.ps1, compiles via
  scripts/build-endpoint-monitor.ps1.
- Completed 18-second meter observation while user had Line In open:
  35 valid samples, -26.39 to -13.29 dBFS, audiodg PID unchanged,
  Windows Audio service running, no >=2 sec low signal. CSV stored
  build/diagnostics/linein-meter-20261128-141529-336.csv.
- Summarizer scripts/summarize-linein-meter.ps1 and
  docs/LINEIN_MONITOR.md added.
- The read-only engine-status script now checks audiodg.exe modules:
  AuralWeaveAPO.dll NOT loaded in audiodg.exe. COM-only registration
  still exists, but no effect association.
- No Windows audio device, protection, driver settings, or app UI
  process changed during this pass. Do not install prototype INF.
- Remaining real activation requires a signed device-associated APO
  extension/component pair and validated Realtek CompositeFX coexistence.

## 2026-11-28: final physical Realtek Line In feasibility findings

See docs/REALTEK_LINEIN_CONCLUSION_TH.md. Enabled KS interfaces:
RtLineInWave_C3 and RtLineInTopo_C3. The topology FX\0 contains
Realtek Composite EFX {AB3B404A-B18F-4b4f-B91F-77F2DE95EB18},
REG_MULTI_SZ; wave reference currently has no FX\0.
The offline Realtek SFX candidate INF uses the wave reference and
0x00010008 additive composite SFX for DEFAULT/SPEECH modes; it never
writes vendor EFX. InfVerif and Inf2Cat passed, zero warnings.
No driver package installed or signed. Wave-to-audio-engine binding
and compatibility with Realtek remain untested.

Native DSP/RNNoise tested 192000Hz stereo synthetic audio successfully.
Realtek DisableSysFx=0; DisableProtectedAudioDG NOT_SET.
There is no trusted code signing certificate with private key in the
inspected stores. APO DLL and catalogs all NotSigned.
The current protected Windows Audio Engine does not load the APO.
This is a concrete external signing/deployment gate, not a completed
user-facing Line In processing feature. Do not present as usable.
Do not disable protected audio, overwrite OEM EFX or interrupt active audio.

## Local test signing completed 2026-11-28

User enabled TESTSIGNING=Yes in BCD and Secure Boot=False.
NtQuerySystemInformation(103) confirms CURRENT kernel CI options
0x00002001, TESTSIGN 0x2 INACTIVE. User reboot required to activate;
never reboot automatically while user is monitoring audio.
New local test signing RSA3072 SHA256 nonexportable certificate:
CE513673FC76EDB2A6E67A96A63554D803E4CCCF, in
LocalMachine My/Root/TrustedPublisher. No private key export.
scripts/sign-test-driver-packages.ps1 signs isolated APO DLL and
Component + Realtek SFX Candidate CATs using SignTool. All valid
local test Authenticode signatures and .cat verified with SignTool /pa.
No INF installed, no audio service stopped, no protected audio bypass.

OEM Realtek oem42.inf/oem43.inf and capture FX registry have read-only
backups in build/driver/test-signed-win10/rollback-backup.
Scripts check-running-testsigning.ps1 and
preflight-test-driver-install.ps1 perform READ-ONLY readiness checks.
The current preflight gate is FALSE only because kernel test mode has
not been enabled by a reboot. Even after reboot, protected audiodg,
Windows 10 INF compatibility and real SFX runtime are UNVERIFIED.
See docs/LOCAL_TEST_SIGNING_TH.md for details and cleanup.