# Passive Windows Line In monitoring

This module helps observe when sound is unusually quiet while someone
listens to the original Line In device. It cannot prove an audio dropout
or an audible timbre change on its own.

## Safety and signal paths

The native AuralWeaveAPOEndpointMonitor.exe opens exactly one Windows
IAudioMeterInformation COM interface on the selected input endpoint.
It NEVER opens IAudioClient/IAudioCaptureClient and does not acquire
exclusive/shared capture ownership. The probe has no DSP attachment and
cannot modify sound. It does not request Windows Audio service restarts,
change audio effects, set Exclusive Mode or replace Realtek driver keys.

It also queries the audiodg.exe PID and the Audiosrv service state.
The CSV contains timestamp, numeric meter levels, process ID, running
status and possible-silence markers only. No raw audio content is stored,
played, transmitted, or sent to another program.

Some audio drivers may not provide a meter; in that case the monitor still
records process/service status and labels the meter as UNAVAILABLE.
It cannot see inside a third-party plugin, differentiate silence from
audio dropout, measure distortion or diagnose clipping from meter peaks alone.

## Build

On the Windows development PC:

    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\build-endpoint-monitor.ps1

## Observe

From repo root, without needing Administrator privileges:

    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\monitor-linein.ps1 -Seconds 120 -IntervalMs 500

Change -Seconds up to 3600 and -IntervalMs from 200 to 10000 as needed.

The wrapper selects the unique active Line In input from
scripts/manage-apo.ps1, or accepts a full -EndpointId. The native
executable refuses endpoints that are not capture devices.

The CSV is in build/diagnostics/linein-meter-YYYYMMDD-HHMMSS-FFF.csv,
written once per sample interval. Existing logs are never overwritten.

Analyze your latest completed monitor run:

    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\summarize-linein-meter.ps1 -AsJson

If you hear the sound suddenly cut or change, note the exact time and
compare with the timestamped log. A low peak lasting at least 2 seconds
is labeled POSSIBLE_SILENCE, not confirmed glitch. A change in audiodg
PID indicates the audio engine process changed, not necessarily audio
dropped. Independent listening or loopback reference is required.

## Live verification completed 2026-11-28

Read-only observation of original active Realtek Line In: 18 seconds,
500ms sample interval. The IAudioMeterInformation interface remained
accessible while the device's separate shared WASAPI capture attempt was
in-use (AUDCLNT_E_DEVICE_IN_USE).

35 valid meter samples, level min -26.39 dBFS, max -13.29 dBFS,
mean approximately -19 dBFS, zero audiodg PID changes, zero Audio Service
not-running samples, zero possible-silence samples.

This was a short test of passive observations only. It does not establish
that APO filters are active in audiodg.exe; current status remains
NO SIGNED DRIVER ASSOCIATION. Realtek effects have not been modified.
