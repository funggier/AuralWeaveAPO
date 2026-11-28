# AuralWeaveAPO — แยก CLSID และ Runtime Probe (28 พฤศจิกายน 2026)

## สถานะที่พิสูจน์ได้

ทดลองบน Windows 10 Pro 22H2 build 19045 x64, เครื่อง Realtek(R) Audio เดิม,
Kernel TESTSIGNING active. งานนี้ยังเป็น **driver lab** ไม่ใช่การเปิดฟิลเตอร์
บน Line In จริง และไม่ใช่ release ของ audio driver.

### Native DLL และตัวตน APO

เพื่อหลีกเลี่ยงการชน COM global ที่ลงทะเบียนแบบ HKCR อยู่เดิม
Native DLL ตอนนี้รองรับ **4 CLSID**:

| บทบาท | Legacy COM-only | Isolated device-relative HKR |
|---|---|---|
| Capture | `{E47AA197-5291-473D-985C-9221E4AA6381}` | `{ACE16894-1FF3-42B3-88C2-C06BCB64A44B}` |
| Render | `{4D805E1C-63A6-4E5C-A736-FAB66F339491}` | `{6A4F36AC-3383-408D-9CE4-53B6C350C8AF}` |

`DllGetClassObject` รองรับทั้ง 4; `Initialize` ตรวจ CLSID ให้ตรง.
`DllRegisterServer` / `DllUnregisterServer` ยังจัดการเฉพาะ 2 ตัว legacy
**ไม่ลงทะเบียน isolated CLSID ลง HKCR**. INF component ใหม่และ Topology SFX
อ้าง isolated capture CLSID ตรงกัน.

Native tests รอบนี้:
- DSP, 64-slot graph, RNNoise, 32 channel, 192 kHz synthetic tests ผ่าน
- 4-class COM smoke (Initialize / LockForProcess / float passthrough / silence / unload) ผ่าน
- สร้าง signed DLL จาก source ล่าสุดและ test-sign component + topology catalog
- `InfVerif /w /u /h` ผ่านสำหรับ 2 isolated INF, `Inf2Cat` ผ่าน
- SHA256 signed isolated DLL: `E48D77B61B1507A644E023578D578C8A96A8F59DA0EC816B4C39FBB782ABAC45`

**ข้อจำกัดการเผยแพร่:** Microsoft มีแนวทาง Windows 10 ที่ใช้
SoftwareComponent ในหน้า Deploying APOs แต่ WDK 10.0.28000 ตรวจ INF แบบ
SoftwareComponent + HKR ที่เขียน AudioEngine\AudioProcessingObjects ไม่ผ่าน
error 2661; รูปแบบ AudioProcessingObject + HKR ผ่าน WDK และ PnP ROOT lab
อย่างไรก็ตาม **ยังไม่พิสูจน์การรองรับ/การ deploy ผ่าน Realtek physical endpoint**.
อย่าแปลผล WDK PASS เป็นสัญญาณให้ force install หรือประกาศพร้อมใช้งาน.

### Runtime Probe ใหม่ (ค่าเริ่มต้นปิด)

Native `src/AuralWeave.APO/ApoRuntimeProbe.hpp` เพิ่มตัวนับเฉพาะ
**isolated Capture**; หลัง APO Initialize ถ้าเปิดโดยตั้ง
`HKLM\SOFTWARE\AuralWeaveAPO\DiagnosticRuntimeProbeEnabled` เป็น DWORD 1
จะพยายามเปิด Shared Memory `Global\AuralWeaveAPO.Trace.<PID>`
(มี Local fallback). ถ้า protected audiodg ไม่อนุญาตให้สร้าง mapping,
APO ต้องทำงานต่อโดยไม่พึ่งตัวตรวจ.

ตัวนับ: `InitializeCalls`, `LockCalls`, `APOProcessCalls`, `ValidFrames`.
Realtime callback ทำเพียง Interlocked increment ใน committed memory:
**ไม่ทำ logging, file I/O, allocation, COM, lock หรือ audio sample export**.
ชั้น smoke มี opt-in ผ่าน environment variable สำหรับเฉพาะชื่อ process
`AuralWeaveAPOSmoke.exe` เพื่อทดสอบโดยไม่เขียน Registry.

ผล smoke: 
`PASS: isolated capture Initialize/Lock/APOProcess shared counters`.
เป็น **synthetic in-process only** ไม่ใช่หลักฐานว่า audiodg.exe เรียก APO.

มี scripts:
- `scripts/observe-apo-runtime.ps1 -AsJson`: read-only ตรวจ module,
  mapping magic/version/PID, callback/frame counters ใน audiodg.exe;
  ไม่ถือว่าพิสูจน์ Discord/OBS แม้ตัวนับเพิ่ม
- `scripts/manage-apo-runtime-probe.ps1 -Action Status|Enable|Restore`:
  ownership-aware เปิดและคืนค่าตัวเลือกเดิมให้เหมือนเดิม; ทดสอบ
  Status → Enable → Status → Restore → Status ผ่าน
- `scripts/test-win10-isolated-packages.ps1 -AsJson`: ตรวจ safety
  ปัจจุบัน **34/34 PASS** รวม isolated GUID และ probe status

สถานะที่ตรวจ audiodg หลังทดลอง:
- PID `3792`, `AuralWeaveAPO.dll` loaded = false
- Runtime mapping = absent, callback counts = unavailable
- ไม่มีการยืนยัน processed frames, Discord/OBS waveform หรือเสียงจริง
- ไม่มี probe Registry toggle หรือ ownership manifest ค้างหลัง Restore

### PnP ROOT แบบไม่ใช่อุปกรณ์เสียง

ใช้ `scripts/build-isolated-apo-pnp-lab.ps1` เตรียม signed DLL รุ่นใหม่
สำหรับ ROOT HWID `ROOT\AURALWEAVEAPO_PNP_LAB_20261128`.
`pnp-isolated-apo-lab.ps1 -Action Install` สร้าง devnode
`ROOT\AUDIOPROCESSINGOBJECT\0000` และ published `oem97.inf`.
`inspect-isolated-pnp-registration.ps1` ยืนยัน registry HKR
สำหรับ CLSID isolated capture/render ทั้งคู่ ชี้ไป DLL ที่เซ็นใน
Windows Driver Store พร้อม hash ตรง. ก่อน rollback `test-win10-pnp-rollback.ps1`
ย่อม FAIL ข้อการถอนเพราะลำดับผิด; หลัง **Rollback จริง** แล้ว 
`test-win10-pnp-rollback.ps1 -AsJson` **12/12 PASS**,
ไม่เหลือ devnode / oem97.inf / journal ค้าง.

ROOT ไม่ใช่ physical Realtek Line In; การผูกและลบ ROOT ใช้พิสูจน์
PnP + HKR registration/ownership rollback เท่านั้น.

### Recovery / OEM safety

- OEM `oem12/oem26/oem42/oem43` ถูก export พร้อม SHA256 และ
  MMDevice/KS FX snapshots ใน build/driver/realtek-activation-backup
- Topology SFX Candidate ยังไม่ลง Realtek; เคยทดสอบ Driver Store-only
  เป็น `oem102.inf` แล้ว rollback ผ่าน
- Realtek OEM Composite EFX `{AB3B404A-B18F-4B4F-B91F-77F2DE95EB18}`
  คงเดิม, protected audio bypass NOT_SET, ไม่มีการ restart Audiosrv/audiodg
- COM-only legacy DLL ใน Program Files ไม่ถูกแทนที่

### งานถัดไปที่ยังเป็น Blocker

1. ตรวจให้ชัดว่า Windows 10 support เส้นทาง class AudioProcessingObject +
   HKR ผ่าน OEM-specific extension/ComponentIDs อย่างไร; WDK syntax PASS ไม่พอ.
2. พิสูจน์ KS pin/mode + OEM EFX coexistence สำหรับ real
   `RtLineInTopo_C3` และ app shared-mode DEFAULT/SPEECH โดยไม่แตะ EFX เดิม.
3. ออกแบบและทดลอง **real-device bind/unbind rollback** ที่ยืนยันเสียงกลับมา,
   journal/SetupAPI/audio health + recovery หลัง PnP reenumeration;
   ยังไม่ต้องไปบังคับติดตั้ง real driver ในขณะเสียงที่ใช้จริงทำงานอยู่.
4. จึงค่อยตรวจ module ใน audiodg + Runtime Probe frame counters และ
   real captured waveform: bypass → gain/EQ → bypass ใน original Realtek
   input โดย OBS/Discord ไม่เปลี่ยนอุปกรณ์.
5. ห้ามปิด Protected Audio, ลบ OEM packages, หรืออ้างว่า APO ทำงานจริง
   ก่อนหลักฐาน audiodg และ waveform.

### หลักฐานเพิ่มเติม — Realtek physical read-only baseline

สร้างและรันทดสอบ `scripts/prove-realtek-apo-processing.ps1 -SampleSeconds 0 -AsJson`
เพื่อตรวจ original MMDevice ID, OEM driver/extension, audiodg module และ
initial/lock/process/frame counter deltas โดย **ไม่เปิดเสียงหรือเขียน Registry**.
ผล: `OriginalLineInStillSelected=true`, Realtek `oem42.inf` ใช้งานอยู่,
OEM extensions `oem12/oem26` อยู่ครบ, ไม่มี AuralWeave driver association,
และ `AudiodgActualAPOProcessObserved=false`.

`scripts/plan-realtek-live-activation.ps1`
อ่าน OEM backup manifest, ตรวจ PnP/driver signatures, setupapi.dev.log
cursor และ blocker สำหรับการวางแผนติดตั้งจริง; รันบนเครื่องได้ผล
`BaselineReadyForControlledTestDesign=true` และ
`CanBindRealtekAutomatically=false`.
หลักฐาน local ใน `build/driver/realtek-apo-process-baseline.json` และ
`build/driver/realtek-activation-readonly-plan.json`.
คำสั่งตรวจเฉพาะแบบอ่านอย่างเดียว:

    .\scripts\prove-realtek-apo-processing.ps1 -SampleSeconds 3 -AsJson
    .\scripts\plan-realtek-live-activation.ps1 -AsJson

**ไม่มีคำสั่ง live bind Realtek ในสองสคริปต์นี้**; ต้องพิสูจน์ automatic
physical rollback และการกู้เสียงก่อนมีการติดตั้งจริง.

### ROOT-only Extension scaffold — offline เท่านั้น

เพิ่ม `drivers/win10/AuralWeaveAPORootExtensionLab.inf` ที่จำกัด Hardware ID
เฉพาะ `ROOT\AURALWEAVEAPO_PNP_LAB_20261128` โดยไม่มี HDAUDIO / SWC
หรือการผูก KS/FX จริง ใช้เป็นต้นแบบสำหรับทดสอบ PnP Extension ownership/
rollback กับอุปกรณ์ ROOT ทดลอง ไม่ให้จับคู่กับ Realtek จริง.
`scripts/build-root-extension-lab.ps1 -AsJson` ผ่าน
`InfVerif /w /u /h`, `Inf2Cat /os:10_VB_X64` และ Catalog test-sign
`Authenticode=Valid`.

ทดสอบ **PnP bind/unbind บน ROOT จริง** โดยใช้
`scripts/test-root-extension-uninstall.ps1 -Action Run -AsJson -Confirm:$false`:
Windows รายงานติดตั้ง Extension `oem102.inf` กับ
`ROOT\AUDIOPROCESSINGOBJECT\0000` สำเร็จ จากนั้น script ใช้
`pnputil /delete-driver oem102.inf /uninstall` **ไม่ใช้ /force**,
ถอน devnode ROOT และลบ journal ownership เรียบร้อย.
ผล `ExtensionWasBoundToSyntheticRoot=true`,
`SafeExtensionUninstallAndRootRollback=true`,
`RealtekUntouched=true`, `AudioDgPidsAfter=[3792]`,
`PhysicalRealtekExtensionRollbackProven=false`.
หลักฐาน local:
`build/driver/root-extension-uninstall-lab/transaction.log`,
`test-result.json`, `completed.json`.
**ห้ามนำผล ROOT ไปสรุปว่าทดลองถอน Realtek ได้แล้ว**;
ยังไม่มีผลต่อ Realtek หรือระบบเสียง. ต้องทดสอบ rollback ของ Extension
บน physical Realtek พร้อมตรวจเสียงจริง ก่อนขยายการติดตั้ง.

อ้างอิง:
- https://learn.microsoft.com/en-us/windows-hardware/drivers/dashboard/deploying-audio-processing-objects
- https://learn.microsoft.com/en-us/windows-hardware/drivers/audio/implementing-audio-processing-objects
