# Windows 10 APO — ROOT AddComponent PnP lab (2026-11-28)

## Goal and safety boundary

ทดลอง PnP `AddComponent` จาก signed Extension INF ของ AuralWeaveAPO บน **ROOT device จำลองเท่านั้น** เพื่อทดสอบการสร้าง child `SWC\VEN_AURA&CID_AWAPO` และการจับคู่กับ isolated APO component INF ก่อนแตะ physical Realtek Line In

- Windows 10 Pro build 19045, TESTSIGNING active, AudioDG PID 3792
- ROOT parent HWID: `ROOT\AURALWEAVEAPO_PNP_LAB_20261128`
- ROOT parent devnode ระหว่างทดสอบ: `ROOT\AUDIOPROCESSINGOBJECT\0000`
- Signed component INF: `AuralWeaveAPOComponentIsolated.inf`; isolated Capture CLSID `{ACE16894-1FF3-42B3-88C2-C06BCB64A44B}`
- ROOT-only extension INF: `drivers/win10/AuralWeaveAPORootChildLinkLab.inf`, ExtensionId `{728035A3-7F47-4F7F-98B4-D4DAA3190861}`
- INF ตั้งใจ **ไม่ใช้ HDAUDIO, KSCATEGORY_AUDIO หรือ FxProperties** จึงไม่สามารถจับคู่กับ Realtek ที่ใช้งานจริง
- Catalog test-signed `Valid`, WDK `InfVerif /w /u /h` exit 0 ทั้ง 3 โหมด, `Inf2Cat /os:10_VB_X64` สำเร็จ

## Test results — IMPORTANT: not a successful AddComponent child attachment

1. `scripts/build-root-child-link-lab.ps1 -AsJson`: PASS catalog/signature/INF.
2. `scripts/test-root-addcomponent-lab.ps1 -Action Plan -AsJson`: Ready/Clear, no existing AuralWeave child, ROOT available.
3. `scripts/test-root-addcomponent-lab.ps1 -Action Run -AsJson -Confirm:$false`: 
   - Stage isolated component `oem97.inf` (without `/install`).
   - Create synthetic ROOT parent device only.
   - `pnputil /add-driver AuralWeaveAPORootChildLinkLab.inf /install` returns 0: `oem158.inf` installed on ROOT parent.
   - SetupAPI log **confirms** `Component Ids = SWC\VEN_AURA&CID_AWAPO` and `{Add Component: exit(0x00000000)}` for parent, HOWEVER PnP enumeration found **NO expected APO child devnode**. The output `SyntheticRootOnlyAddComponentObserved=false` is a deliberate failure, not a pass.
   - SetupAPI additionally shows parent node has no associated service and `Device not started (unknown reason): Device has no problem`. This synthetic parent limitation *may* explain missing child, but cause remains unproven.
   - Therefore **DO NOT infer** actual Realtek `AddComponent` compatibility from INF verification or this ROOT test.
4. Safe `finally` rollback succeeded:
   - `pnputil /delete-driver oem158.inf /uninstall` without `/force`, exit 0.
   - Removed synthetic ROOT parent and isolated component staging `oem97.inf` (only owned packages).
   - No child/devnode, no `ProgramData\AuralWeaveAPO\root-addcomponent-lab.json` transaction left.
   - `SafeOwnedRollbackCompleted=true`, `FinalStatus=ROLLED_BACK`, original Realtek OEM Composite EFX unchanged, COM-only unchanged, protected audio bypass unchanged, audiodg PID 3792.
5. `scripts/test-root-addcomponent-rollback.ps1 -AsJson` **12/12 PASS** for negative-test logging, cleanup and safety. These checks intentionally include `PnPAddComponentChildCreationPassed=false`: passing rollback checks is not a successful PnP child creation.
6. Existing *simpler* ROOT-only extension ownership lab with `AuralWeaveAPORootExtensionLab.inf`: `ExtensionWasBoundToSyntheticRoot=true`, safe removal complete, and `scripts/test-root-extension-rollback.ps1 -AsJson` **16/16 PASS**. This proves extension attach/remove only, not `AddComponent`.

### Local evidence (ignored by Git)

- `build/driver/root-addcomponent-lab/events.log`
- `build/driver/root-addcomponent-lab/bound-observation.json`
- `build/driver/root-addcomponent-lab/test-result.json`
- `build/driver/root-addcomponent-lab/completed.json`
- `build/driver/test-signed-win10-isolated/RootChildLinkLab/` (signed INF/CAT)
- `C:\Windows\INF\setupapi.dev.log` around 2026-11-28 16:07:31
- `build/driver/root-extension-uninstall-lab/` for successful simpler extension-only trial

### Read-only checks and recovery

Run from elevated PowerShell at repository root:

```powershell
.\scripts\test-root-extension-rollback.ps1 -AsJson
.\scripts\test-root-addcomponent-rollback.ps1 -AsJson
.\scripts\test-root-addcomponent-lab.ps1 -Action Plan -AsJson
.\scripts\test-root-addcomponent-lab.ps1 -Action Recover -AsJson -Confirm:$false
.\scripts\test-win10-isolated-packages.ps1 -AsJson
.\scripts\observe-apo-runtime.ps1 -AsJson
```

The `Recover` command operates only on an existing, fingerprint-matched synthetic ROOT transaction; currently returns `NOTHING_TO_RECOVER`. Avoid blindly rerunning `Run` because the missing child is an unresolved compatibility condition.

## Remaining gates before binding real Realtek 0897

1. Determine why Windows processed `Add Component` but did not enumerate a child on synthetic APO-class parent. Consider an alternative isolated **spare MEDIA parent device** and verify class/PNP binding semantics without involving original Realtek.
2. Validate Windows 10 shipping requirements: `SoftwareComponent` guidance versus isolated `AudioProcessingObject` INF that passes current WDK and synthetic PnP. Do not assume Windows 10 production support from verifier success alone.
3. Complete truly physical `Realtek 0897` extension install/uninstall rollback with reboot/re-enumeration restoration and original OEM EFX and captured audio health, before any `/install` to original audio hardware.
4. Only after physical safe binding, verify signed DLL loaded inside `audiodg.exe`, native `Initialize/LockForProcess/APOProcess` counter deltas, and actual OBS/Discord Bypass → Gain/EQ → Bypass waveform using **unchanged** physical Line In.
5. Do not disable Protected Audio or replace Realtek's EFX / OEM packages. `OriginalRealtekLineInProcessingConfirmed=false` remains the truth.

**Bottom line:** signed INF + ROOT extension install/uninstall and rollback mechanisms are progressing; **full AddComponent child PnP did not pass**. Original Realtek Line In is unchanged and has not yet been processed by this APO.
