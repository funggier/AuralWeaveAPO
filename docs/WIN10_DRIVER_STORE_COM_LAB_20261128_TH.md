# AuralWeaveAPO — Windows 10 Driver Store / COM ownership lab (2026-11-28)

## Scope and baseline

ตรวจบนเครื่องจริง Windows 10 Pro 22H2 build 19045, running kernel TESTSIGNING ACTIVE
(CodeIntegrityOptions=0x00202203). ไม่เปลี่ยน Line In (Realtek(R) Audio),
Audiosrv, AudioEndpointBuilder, OEM Realtek FX, Protected AudioDG หรือ
Capture/Render FxProperties. ไม่มีการสั่งหยุด audiodg.exe หรือแอปที่ใช้เสียงอยู่

- Repo: T:\Space\Projects\ProjectsProgram\AuralWeaveAPO; GitHub: funggier/AuralWeaveAPO
- Start commit: 2f8f73b (clean)
- Hardware: HDAUDIO\FUNC_01&VEN_10EC&DEV_0897&SUBSYS_18491897
- Original OEM: oem42.inf, Realtek effects oem43.inf
- OEM Composite EFX: {AB3B404A-B18F-4b4f-B91F-77F2DE95EB18}
- Capture CLSID: {E47AA197-5291-473D-985C-9221E4AA6381}
- Render CLSID: {4D805E1C-63A6-4E5C-A736-FAB66F339491}

## Results on the actual Windows machine

1. TESTSIGNING, signing trust, signed Component DLL/CAT and SFX Candidate CAT,
   original Realtek backup all pass existing preliminary preflight. This does
   NOT authorize binding the experimental SFX candidate to an active device.
2. New read-only script: scripts/audit-win10-apo-deployment.ps1. Reports
   native/WOW64 COM registration, ownership, DLL hashes and Authenticode,
   source/staged INF hashes, WDK InfVerif, OEM endpoint/topology EFX,
   KS Wave FX\0, SoftwareComponent instances and audiodg module status.
   JSON: build\driver\test-signed-win10\audit-after-reboot.json.
3. Existing COM-only points to C:\Program Files\AuralWeaveAPO\AuralWeaveAPO.dll
   SHA256 246222B824B13C760719E3A7964BE0209EDEE7111467B5FD0C2FC9EB7B0A0D8A,
   Authenticode NotSigned. ProgramData\AuralWeaveAPO\com-only.json matches.
   Both Capture/Render CLSIDs collide with those declared by the Component INF.
4. Signed package DLL is distinct, SHA256
   AE99E72D6DDFCDE00B7B3561C7FBB17EAA0B7F87821B53B2CAA69938CEEF6761
   and Authenticode Valid; the COM-only installed DLL is NOT this signed DLL.
5. WDK 10.0.28000 InfVerif /w on Windows 10 Component INF: exit 1627,
   errors 1320,1321,2660,2661 (HKCR registry isolation / class rules).
   Realtek SFX candidate passes InfVerif /w with exit 0, but runtime KS
   association, pin/mode and coexistence are not proven. Realtek's old OEM
   oem43.inf also uses legacy HKCR, which does not waive current validation.
6. Endpoint and KS topology vendor Composite EFX still contain only the OEM
   CLSID above. Realtek KS Wave FX\0 remains absent. audiodg.exe has not
   loaded AuralWeaveAPO and no realtime APOProcess callback is proven.

## Actual Component Driver Store stage/rollback

New script: scripts/component-driver-store-lab.ps1
Actions: Plan, Status, Stage, Rollback. Component package only — NEVER stages
RealtekSfxCandidate and NEVER passes /install, /uninstall, /force, /reboot.

- Stage used pnputil /add-driver with the signed Component INF, published
  as **oem97.inf**, no AuralWeave SoftwareComponent bound. Realtek EFX unchanged,
  audiodg PID remained 3792.
- Rollback used pnputil /delete-driver oem97.inf with no /force or /uninstall.
  It verifies the recorded published INF, unique new package, source INF
  SHA256, unbound component status and vendor EFX before deletion.
- First rollback: pnputil had already deleted oem97.inf successfully but the
  script errored when setting a missing PSCustomObject.RolledBack property.
  Fixed with Add-Member and crash-recovery branch that checks exact successful
  pnputil delete log and absence of the published INF before closing state.
- Confirmed recovery and repeated full Plan -> Stage -> Rollback -> Status.
  **Second full round PASS**, no AuralWeave Component INF in Driver Store and
  no open transaction. No Realtek oem42/oem43 package was deleted or changed.
- Local evidence: build\driver\local-stage-lab\driver-store-lab.log,
  completed-rollback.json. A temporary transaction record is under
  C:\ProgramData\AuralWeaveAPO\driver-store-lab.json only while active.

## Actual COM-only ownership migration rehearsal

New scripts:
- scripts/rehearse-com-only-handoff.ps1
- scripts/recover-com-only-handoff.ps1

The rehearsal backs up the exact existing DLL and management manifest,
unregisters both known-owned COM CLSIDs, confirms absence, then re-registers
the **same original DLL**, restoring its byte-identical ownership record.
It refuses if the DLL is in audiodg, an APO component/endpoint is bound,
or COM ownership / OEM EFX has changed.

The first synchronous invocation timed out after successful unregister.
The missing COM state was detected immediately and restored from the saved
backup; added standalone idempotent recovery tool for interruption safety.
Reran as a managed long-lived PowerShell process to avoid launcher timeout.
Full rehearsal result: UnregisteredAndVerified=true,
IdenticalComRegistrationRestored=true, OriginalManagementRecordRestored=true,
original/restored SHA256 identical, Realtek EFX unchanged, audiodg PID
3792 before and after, exit 0. No Realtek driver binding attempted.
Local evidence: build\driver\local-com-lab\com-rehearsal-result.json.

## Regression test and verified outcome

New read-only script:
    .\scripts\test-win10-deployment-gates.ps1 -AsJson

Result **13/13 checks PASS**: OS, Test Mode, package signatures,
source/staged consistency, OEM EFX at two locations, Wave FX absent,
COM restored + ownership hash, no bound AuralWeave SoftwareComponent,
no open Driver Store transaction, no staged Component, audiodg running,
and explicitly no unverified live activation claim.

Routine read-only commands in elevated PowerShell at repo root:

    .\scripts\audit-win10-apo-deployment.ps1 -AsJson
    .\scripts\component-driver-store-lab.ps1 -Action Status -AsJson
    .\scripts\rehearse-com-only-handoff.ps1 -Action Plan -AsJson
    .\scripts\recover-com-only-handoff.ps1 -AsJson
    .\scripts\test-win10-deployment-gates.ps1 -AsJson

Driver Store ONLY test commands (no device bind):

    .\scripts\component-driver-store-lab.ps1 -Action Stage -AsJson -Confirm:$false
    .\scripts\component-driver-store-lab.ps1 -Action Rollback -AsJson -Confirm:$false

Do not run COM Rehearse via synchronous launcher that kills a process at
15 seconds: full COM register/unregister/audit round took about 19 seconds.
Use a managed long-running process. If interrupted, inspect COM status,
then run recover-com-only-handoff.ps1 rather than manually overriding CLSIDs.

## Outstanding blockers before actual Windows Audio Engine activation

1. Prove a Windows 10 compatible Component INF registration and driver
   store COM resolution, addressing current HKCR / InfVerif issues.
2. Prove device-specific KS connection, RtLineInWave_C3 / RtLineInTopo_C3,
   DEFAULT/SPEECH modes, and **additive** Composite SFX without damage
   to Realtek OEM Composite EFX. Offline INF syntax is insufficient.
3. Build a **bind/unbind** transaction with SetupAPI / PnP verification,
   exact rollback of owned extension/component and COM-only state, audio
   health checks, and recovery from re-enumeration/reboot. Current script
   only proves Driver Store staging rollback, NOT live driver unbinding.
4. Only after those gates, activate on original Line In in an audio-safe
   test window and verify audiodg.dll module + actual Initialize,
   LockForProcess and APOProcess counters, then compare OBS/Discord
   Bypass -> Gain/EQ -> Bypass against real audio waveform/RMS.
5. If loading fails: inspect SetupAPI, Audio/CodeIntegrity ETW and event
   logs. Do not disable Protected Audio, kill audiodg, modify OEM EFX or
   silently reconfigure RAW/Exclusive paths.
6. Do not label as functioning audio driver or ship via Setup/Repair yet.
   VST realtime IPC is still separately incomplete.

References:
https://learn.microsoft.com/en-us/windows-hardware/drivers/dashboard/deploying-audio-processing-objects
https://learn.microsoft.com/en-us/windows-hardware/drivers/audio/implementing-audio-processing-objects
https://learn.microsoft.com/en-us/windows-hardware/drivers/develop/porting-inf-to-windows-driver
https://learn.microsoft.com/en-us/windows-hardware/drivers/devtest/pnputil-command-syntax

**Success in this pass:** Real Windows Driver Store Stage/Rollback and
owned COM-only unregister/restore are verified with rollback evidence.
**Not yet successful:** audio through AuralWeaveAPO in original Line In
for Discord/OBS; no audiodg APOProcess proof.
