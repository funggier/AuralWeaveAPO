# VST2/VST3 out-of-process host — staged, not a live APO effect

The original AuralWeave native VST loaders are already present under
src/AuralWeave.Native/src/vst2_plugin.cpp,
src/AuralWeave.Native/src/vst3_plugin.cpp,
src/AuralWeave.Native/src/vst_editor_window.cpp.

These are compiled into a standalone AuralWeaveAPOVstHost.exe in the
AuralWeaveAPO build. This separate executable is not loaded into the
Windows audio engine as an APO.

## What works now

- Windows x64 C++ native compilation of the original VST2/VST3 loader code
  into a separate executable, using the pinned VST3 SDK headers.
- An --info command that does not load any plugins.
- A --probe command for manually selected absolute x64 VST2 .dll
  or VST3 .vst3 module paths, intended to test 25 stereo blocks of
  synthetic audio at 48kHz. This is not yet validated against arbitrary
  third-party plugins or wired into the AuralWeaveAPO UI.
- The probe refuses to load third-party code if launched elevated
  as Administrator, because the current desktop app is elevated for
  writing HKLM. A separate process does not automatically imply a
  restricted sandbox: plugins still have the normal Windows user rights
  of the host process.

Build: powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\build-vst-host.ps1

No-plugin smoke test: .\build\apo\AuralWeaveAPOVstHost.exe --info

## Not working yet

- Real-time IPC between VST host and APO inside audiodg.exe.
- Shared-memory frame queues / completion signaling, verified memory
  visibility, underrun fallback and deterministic bounded latency.
- Dedicated limited-privilege user token and per-plugin crash isolation.
- Safe lifecycle, dynamic state and editor synchronization with WPF app.
- Accurate VST audio processing through Discord/OBS original Line In.
- Signed Windows driver extension/package associating the APO with Realtek.

We must not run arbitrary VST plugin DLLs inside audiodg.exe:
a plugin can crash, block or allocate in its process callback, taking down
Windows audio for other applications. The original AuralWeave router
could safely tolerate a plugin crash affecting its own separate process,
but the APO runs in Windows Audio Engine. The host/IPC design must include
a non-blocking bounded callback path, configurable latency and bypass
on missed deadlines. A user-selected external plugin must not silently
receive Administrator rights.

This document differentiates compiled host functionality from actual
audio processing. This is not a production VST integration yet.
