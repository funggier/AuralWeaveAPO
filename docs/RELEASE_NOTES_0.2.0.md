# AuralWeaveAPO v0.2.0 — Windows x64 Installer

AuralWeaveAPO now has a branded Windows Setup EXE using the original
AuralWeave logo and a separate self-contained WPF application.

## What is included
- Standard Windows installation wizard with optional Desktop shortcut.
- Windows Programs and Features / Settings application entry.
- Start Menu links for Launch, Repair, and Uninstall.
- Repair mode from Programs and Features (Modify) or Start Menu, using
  the locally cached Setup EXE.
- Automatic Inno Setup Uninstaller; safe reinstall/upgrade.
- Original AuralWeave-style Audio Endpoint APO list and per-endpoint
  Filter editor with a Back button and system tray icon.
- Native 64-filter graph, Gain, Noise Gate, EQ 3/5/7, Compressor, Limiter,
  RNNoise Standard; compatible filter parameters stored per endpoint.

## Verified on Windows 10
- Setup compiled with Inno Setup 6.7.1, installed successfully.
- Repair recreated a deleted installer-owned file.
- Uninstaller removed program files and Windows installed-app entry.
- Reinstall restored app with preserved user appearance settings.
- Separate experimental APO COM-only DLL remained unchanged.

## Important limitations
- This EXE installs the Desktop application only. The Realtek Line In
  audio path is NOT yet bound to AuralWeaveAPO through a signed driver INF.
  Discord/OBS have not been confirmed to receive APO-processed audio.
- VST2/VST3 isolated host prototype exists but real-time IPC is not yet
  connected to the Windows audio path.
- This installer EXE is unsigned and may prompt Windows SmartScreen.
  It does not disable Windows driver signature enforcement or change
  the original Realtek audio enhancements.
- Uninstall preserves user presets, endpoint preferences, and the
  separately registered developer COM-only APO. See docs/INSTALLER.md.

Use AuralWeaveAPO-Setup-x64.exe for normal installation, Repair,
Upgrade and Uninstall. See docs/INSTALLER.md for details.
