# AuralWeaveAPO Windows Installer / Repair / Uninstaller

The official graphical installer is AuralWeaveAPO-Setup-x64.exe, built with
Inno Setup 6.7+ and branded with the original AuralWeave logo and icon.
It supports Windows 10/11 x64, elevation via UAC, custom installation path,
Start Menu shortcuts, optional desktop shortcut, normal Windows Add/Remove
Programs integration, and an automatic uninstaller.

## Install and upgrade

Run AuralWeaveAPO-Setup-x64.exe and follow the wizard. A previous version of
the WPF application can be upgraded in place once it has exited the System
Tray. Installer Restart Manager integration prompts to close running apps that
hold program files; no Windows audio devices/drivers are modified.

This installer includes the self-contained .NET 8 Windows x64 WPF runtime
(no separate .NET Desktop Runtime installation required). The application is
installed under Program Files by default and has the AuralWeave logo.
There is an optional desktop shortcut.

## Repair

Windows Programs and Features -> AuralWeaveAPO -> Modify/Repair,
or Start Menu -> AuralWeaveAPO -> Repair AuralWeaveAPO.

Both launch the stored same graphical setup EXE with /REPAIR=1. Repair
recopies the packaged program binaries and reinstalls Start Menu links.
It preserves the current endpoint enable/disable data and all filter presets,
skins and settings. It does not restore arbitrary external plugins or
install/activate Windows audio driver packages.

If the bundled maintenance installer has been removed/corrupted, run the
downloaded AuralWeaveAPO-Setup-x64.exe again to repair.

## Uninstall

Windows Settings -> Apps or Control Panel -> Programs and Features ->
AuralWeaveAPO -> Uninstall, or Start Menu -> AuralWeaveAPO -> Uninstall.

The Inno Setup uninstaller removes its owned application files, Start Menu
shortcuts, and Windows installed-app registration. By default it deliberately
preserves the user's presets/ and settings/ directories (when present) and
HKLM\SOFTWARE\AuralWeaveAPO\Endpoints user preferences.

The existing experimental COM-only registered APO DLL is a separate
component (C:\Program Files\AuralWeaveAPO\AuralWeaveAPO.dll). This app
installer does not touch it, associate it with Realtek, or remove it on UI
uninstall. Before a production APO driver installer can be shipped, the
driver INF and its independent rollback/signature rules must be completed.

## Build installer

Use an elevated Windows PowerShell with the .NET 8 SDK and Inno Setup 6.7+:

    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\build-installer.ps1

Result: dist\AuralWeaveAPO-Setup-x64.exe

The setup is currently unsigned (Microsoft SmartScreen may warn). Signing a
publisher identity is separate from Microsoft Audio Driver/WHQL signing.
Do not bypass or disable Windows driver-signature enforcement.

## QA

- WPF publish self-test (endpoint-specific filters, 64 native stages)
- system tray minimize/restore/close test
- Inno Setup graphical wizard compilation
- executable Authenticode/signature and manifest verification
- installed app version, maintenance copy, uninstall registry and shortcuts
- repair after deliberately removing a known managed file
- uninstall/reinstall roundtrip that preserves user state

Verification claims should be made only for QA steps that actually pass.

## Verified on the Windows 10 test system (28 November 2026)

- Inno Setup v6.7.1 compiled AuralWeaveAPO-Setup-x64.exe successfully.
- Setup EXE contains the AuralWeave logo in the live Setup window, not
  only in a build script.
- The self-contained Windows x64 EXE version is 0.2.0.
- Migrated from the legacy WPF installer. Backed up user appearance settings
  and exported endpoint settings before migration.
- Verified installer exit code 0, installed EXE/maintenance EXE and
  unins000.exe exist; Windows uninstall registry DisplayName= AuralWeaveAPO,
  DisplayVersion=0.2.0, and ModifyPath points to the repair installer.
- Deleted only the setup-owned documentation file docs\DESKTOP_UI.md and
  executed saved Maintenance\AuralWeaveAPO-Setup.exe /REPAIR=1: installer
  returned 0 and restored the missing file.
- Verified repair kept the appearance.json SHA256 and the separately
  registered experimental COM APO DLL SHA256 unchanged.
- Ran the generated Windows uninstaller (unins000.exe) from the installed
  folder with a silent test: it removed all installer-owned binaries,
  maintenance setup copy, and Windows installed-app registration.
- Verified uninstall preserved user settings and COM APO.
- Reinstalled from the standalone EXE, exit 0; verified settings remain,
  maintenance setup and uninstaller are present.
- The system's Realtek device properties and audio drivers were not edited.
- Installer Authenticode status: NotSigned. This is not equivalent to a
  Microsoft audio driver package or a digitally signed APO extension.

This QA describes the desktop installer. It does not validate that
Discord/OBS receive audio processed by the APO through the original Line In.
