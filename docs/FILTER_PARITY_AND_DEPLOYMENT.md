# Filter parity and real-device deployment status

Verified on 2026-11-28 against the actual repositories:
- AuralWeave native source: src/AuralWeave.Native/include/auralweave/filter_chain.hpp
- AuralWeave ordered implementation: src/AuralWeave.Native/src/filter_chain.cpp
- AuralWeave C# FilterKind and presets: src/AuralWeave.Core/FilterStage.cs
- AuralWeaveAPO native engine: src/AuralWeave.APO/ApoFilterGraph.cpp
- AuralWeaveAPO WPF editor: src/AuralWeaveAPO.Desktop

## Stage parity

| Original AuralWeave | APO status | Details |
|---|---|---|
| Gain | Implemented and native-tested | 0–400% in APO; original AuralWeave's own UI limits may differ |
| Noise Gate | Implemented and native-tested | Threshold, independent gate state |
| Limiter | Implemented and native-tested | Zero-lookahead peak limiter |
| EQ 3 bands | Implemented and native-tested | Low/mid/high settings |
| EQ 5 bands | Implemented and native-tested | Five separate bands |
| EQ 7 bands | Implemented and native-tested | Seven separate bands |
| Compressor | Implemented and native-tested | Ratio, threshold, attack, release, makeup |
| RNNoise Standard | Implemented and native-tested | Original pinned Xiph v0.1.1 model, original AuralWeave Native resampler; works for mono/stereo, up to ~10ms additional frame latency per RNNoise instance |
| VST2 / VST3 | NOT wired to APO processing | Original AuralWeave Native VST hosting exists in repo; injecting arbitrary external plugin DLLs into audiodg.exe is unacceptable for a stable Windows audio engine. Needs an isolated host/IPC, bounded latency and transparent failure/bypass behavior. |
| PitchShift (FilterKind=7) | Reserved in original | Original core marks it reserved for legacy presets; not part of the current native AuralWeave FilterChain |

APO now accepts **up to 64 ordered stages**, allows duplicate built-in
filters, stores independent state per instance, and persists configuration
per exact Windows MMDevice endpoint. These conditions are tested offline.
StageSchemaVersion=2 and StageCount (up to 64) are stored in
HKLM\SOFTWARE\AuralWeaveAPO\Endpoints\{GUID}. Each stage stores its own
Kind/Enabled/parameters. The original five-slot schema is read for backward
compatibility. All new registry reads happen when the APO instance
initializes, NOT on the real-time process callback.

RNNoise v0.1.1 and audio resampler implementation have been taken from the
AuralWeave Native code, linking the RNNoise sources and preserving their
COPYING notice. The original AuralWeave repository is left untouched.
The current RNNoise processor supports mono/stereo only and is automatically
bypassed on 3+ channel streams, preserving other filters in the chain.
This should be indicated in the editor, not presented as guaranteed surround
noise reduction.

## What "actually works" means

**Compiled DSP vs live Windows audio processing are distinct.**

What is proven:
- Native APO DLL builds and both classes pass COM offline smoke tests.
- Native graph processes Float32 audio with arbitrary order and duplicate
  filters, including the real Xiph RNNoise model, up to 64 instances.
- WPF endpoint settings persist 64 slots and RNNoise independently by device.
- User-facing editor handles each exact Windows capture/render endpoint.
- Existing Realtek capture Composite Endpoint Effect is not modified.
- Windows Start Menu desktop UI and system-tray app are installed and tested
  independently of the native driver.

What is **not** yet proven:
- The **original Realtek Line In** audio stream executing our APO inside
  audiodg.exe, or Discord/OBS receiving our processed signal.
- A hardware-compatible Microsoft-supported signed **extension INF plus
  component INF** that preserves Realtek's RtkRecEFX composite effect and
  registers the AuralWeaveAPO effect in the exact capture topology.
- VST2/VST3 processing via a separate isolated plugin host.
- Low-latency / dropout performance under real Discord/OBS workloads.

The tested Windows 10 Line In driver is Realtek(R) Audio
6.0.9879.1 (oem42.inf), HDAUDIO\FUNC_01&VEN_10EC&DEV_0897&
SUBSYS_18491897&REV_1004. The Line In endpoint already has its
own Realtek Composite Endpoint Effect. The APO DLL is unsigned.
The Windows shell can be elevated, but Administrator status does not replace
the required signed deployment and original driver integration.

The verified Windows 10 APO component INF class is SoftwareComponent; for
Windows 11 it is AudioProcessingObject. Microsoft's componentized model
requires a per-audio-driver PnP child APO component plus an extension INF.
There is no safe, universal registry trick to attach the APO to any
physical endpoint on any driver. Do not replace the vendor composite effect,
disable driver-signing enforcement, or set DisableProtectedAudioDG to load
an unsigned APO. No such changes were made.

## Steps to real deployment

1. Obtain/verify Realtek physical parent exact compatible hardware ID and
   Kernel Streaming pin category for the chosen Line In signal path.
2. Design the device-specific **signed** extension INF and Windows 10
   SoftwareComponent APO INF from Microsoft's SysVAD componentized samples.
   Preserve/append OEM effects using validated driver association semantics;
   do not assume manual FxProperties edits are sufficient.
3. Acquire the required driver package-signing infrastructure/partner process.
   Validate installation, uninstall and rollback with a *separate test device*
   before modifying the user's only Realtek input.
4. Prove that audiodg.exe instantiates/locks the APO, measure non-silent
   audio in/out, then verify OBS and Discord with the original Line In device.
5. Add VST2/VST3 out-of-process host, including bounded frame queues,
   crash recovery, plugin state and deterministic bypass behavior.

Microsoft references:
- https://learn.microsoft.com/en-us/windows-hardware/drivers/audio/implementing-audio-processing-objects
- https://learn.microsoft.com/en-us/windows-hardware/drivers/dashboard/deploying-audio-processing-objects
- https://github.com/microsoft/Windows-driver-samples/tree/main/audio/sysvad/TabletAudioSample