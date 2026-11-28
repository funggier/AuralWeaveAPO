# AuralWeaveAPO — Windows 10 isolated APO / PnP lab (2026-11-28)

> **อัปเดตล่าสุด 15:56:** ช่วงผลก่อนหน้าในเอกสารนี้มี CLSID/Hash ของ DLL
> รุ่นเก่าจาก PnP lab แรก ให้ถือว่าเป็นประวัติการทดสอบเท่านั้น.
> ปัจจุบัน isolated Capture `{ACE16894-1FF3-42B3-88C2-C06BCB64A44B}`,
> Render `{6A4F36AC-3383-408D-9CE4-53B6C350C8AF}`,
> signed DLL SHA256 `E48D77B61B1507A644E023578D578C8A96A8F59DA0EC816B4C39FBB782ABAC45`;
> ผ่าน PnP ROOT HKR re-install/rollback และ 12/12 after-rollback,
> 33/33 safety regression. มี Runtime Probe เพิ่มแล้วแต่ **audiodg
> ไม่ได้โหลด APO**. ดู [WIN10_APO_RUNTIME_PROBE_20261128_TH.md](WIN10_APO_RUNTIME_PROBE_20261128_TH.md)
> สำหรับความคืบหน้าล่าสุดและข้อจำกัด Realtek live binding.

---

## ขอบเขตและผลลัพธ์ที่ยืนยันได้

ทำงานบน Windows 10 Pro 22H2 build 19045 x64, kernel TESTSIGNING ACTIVE.
เครื่องใช้ Realtek(R) Audio จริงพร้อม Original Line In; ห้ามเปลี่ยน Capture
device ที่ Discord/OBS ใช้. โปรเจกต์ที่ใช้จริงคือ
T:\Space\Projects\ProjectsProgram\AuralWeaveAPO.

**ผ่านการทดลองจริง:**
- สร้าง Windows 10 AudioProcessingObject class INF ที่ใช้ HKR แทน SoftwareComponent/HKCR
  และตรวจ InfVerif /w, /u, /h (exit 0 ทั้งหมด) ด้วย WDK 10.0.28000.
- ใช้ Inf2Cat /os:10_VB_X64 และเซ็น component DLL + catalogs
  ด้วย LocalMachine certificate เดิม. เป็นเพียง self-signed test, ไม่ใช่ WHQL.
- Windows รับแพ็กเกจ Component INF รุ่นใหม่เข้า Driver Store และถอนได้.
- Windows รับแพ็กเกจ Realtek Topology SFX Extension เข้า Driver Store และถอนได้
  **โดยไม่มี /install** ไม่แก้ Realtek driver/FX.
- สร้าง **อุปกรณ์ทดลอง ROOT แบบไม่ใช่อุปกรณ์เสียง** ด้วย devcon.exe install
  (HWID ROOT\AURALWEAVEAPO_PNP_LAB_20261128) เพื่อตรวจ PnP APO class registration.
- PnP instance จริง: ROOT\AUDIOPROCESSINGOBJECT\0000; published INF oem97.inf.
  Device InstanceId ไม่ได้ขึ้นต้นด้วย HWID; แก้สคริปต์ให้ตรวจ
  DEVPKEY_Device_HardwareIds และ DEVPKEY_Device_DriverInfPath เพื่อแยกอุปกรณ์ถูกตัว.
- Windows สร้าง registry HKR ใต้
  HKLM\SYSTEM\CurrentControlSet\Control\Class\
  {5989fce8-9cd0-467d-8a6a-5419e31529d4}\0001
  ทั้ง Classes\CLSID\Capture/Render\InprocServer32 และ
  AudioEngine\AudioProcessingObjects\Capture/Render.
- InprocServer32 ใน HKR ชี้ไปยังไฟล์ AuralWeaveAPO.dll
  ใน C:\Windows\System32\DriverStore\FileRepository\
  auralweaveapopnplab.inf_amd64_8ba03594d7c155c5\AuralWeaveAPO.dll
  (Authenticode Valid; SHA256
  AE99E72D6DDFCDE00B7B3561C7FBB17EAA0B7F87821B53B2CAA69938CEEF6761).
- ทดสอบติดตั้ง/ถอน PnP ROOT device จริงหลายรอบ; หลังการทดลอง
  ลบ ROOT devnode และ oem97.inf ที่ตนเองติดตั้งครบ;
  COM-only เดิมยังชี้ C:\Program Files\AuralWeaveAPO\AuralWeaveAPO.dll
  พร้อม hash และ ownership manifest ตรงเดิม; OEM Realtek EFX ยังอยู่ครบ;
  audiodg.exe PID 3792 ไม่ถูก restart.
- ทดสอบ read-only safety gate รุ่นใหม่ **27/27 PASS**;
  PnP HKR/signature/rollback regression อีก **11/11 PASS**;
  รุ่นเดิม 13/13 PASS; native DSP/64-stage graph/COM synthetic smoke PASS.

**ยังไม่ผ่าน:**
- ยังไม่มี SFX extension ตัวใหม่ผูกกับ Realtek physical device จริง.
- PnP ROOT devnode ไม่ใช่ real audio endpoint และไม่มี APOProcess บน Line In.
- audiodg.exe ยังไม่โหลด AuralWeaveAPO; ไม่ทราบว่า Windows Audio Engine
  จะเลือก SFX candidate หรือรูปแบบ RAW/Exclusive ใน Discord/OBS อย่างไร.
- ยังไม่มี bind/unbind watchdog ที่พิสูจน์ว่าสามารถ rollback จริงหลังการ
  re-enumerate physical Realtek และกลับมาใช้เสียงได้โดยไม่ต้องลง OEM ใหม่.
- Windows 10 legacy Component INF เดิมยังไม่ผ่าน modern InfVerif (HKCR)
  แต่ **new isolated INF ผ่านแล้ว**. ต้องใช้ new INF สำหรับเส้นทางใหม่.
- ตัว signed DLL/INF ที่ทดลองในรอบนี้อ้างถึง CLSID เดิมของ COM-only
  แต่ลงทะเบียนแบบ **HKR device-relative**; การทดสอบไม่พิสูจน์ว่า APO ที่
  ผูก Realtek จะ resolve เฉพาะ device-scoped COM แทน global HKCR ได้ถูกต้อง.
  ก่อนลงจริงควรใช้ isolated CLSID ใหม่แยกจาก legacy COM-only และทดสอบ
  COM activation / compatibility กับ signed DLL รุ่นที่รองรับ CLSID นั้น.

## ข้อค้นพบจาก Realtek KS

จาก Registry จริง:
- KSCATEGORY_AUDIO parent ของ HDAUDIO DEV_0897 มี interface references
  #RtLineInTopo_C3 และ #RtLineInWave_C3.
- RtLineInTopo_C3\Device Parameters\FX\0 มี vendor EFX REG_MULTI_SZ
  PKEY_CompositeFX_EndpointEffectClsid (PID 15) =
  {AB3B404A-B18F-4b4f-B91F-77F2DE95EB18}
  และ EFX modes DEFAULT, SPEECH; association GUID เป็น zero.
- RtLineInWave_C3 ยังไม่มี FX\0.
- Offline candidate ใหม่เขียนเฉพาะ topology SFX (PID 13, REG_MULTI_SZ
  APPEND 0x00010008) และ SFX modes (PID 5, REG_MULTI_SZ NOCLOBBER 0x00010002)
  ไม่แตะ EFX PID 15 หรือ EFX modes PID 7. **นี่เป็น intended INF behavior,
  ยังไม่พิสูจน์ว่า SetupAPI จะใช้ interface นี้ใน live Realtek graph.**
- Windows PnP ของ Realtek physical media driver:
  oem42.inf; ติดตั้ง Extension เดิมอย่างน้อย oem12.inf (Realtek) และ
  oem26.inf (A-Volute). OEM APO component oem43.inf เป็นอีกแพ็กเกจ.
  ทุกตัวถูกสำรองผ่าน pnputil /export-driver พร้อมไฟล์ REG และ SHA256.
- สำรองล่าสุด: build\driver\realtek-activation-backup\20261128-154351\manifest.json;
  ไฟล์นี้เป็นหลักฐาน snapshot ไม่ใช่ rollback อัตโนมัติ.
  ห้ามลบ oem12/oem26/oem42/oem43 เพื่อบังคับ APO ใหม่.

## Scripts

**Build แบบ offline:**
    .\scripts\build-isolated-win10-apo-package.ps1 -AsJson
    .\scripts\build-topo-sfx-package.ps1 -AsJson
    .\scripts\build-isolated-apo-pnp-lab.ps1 -AsJson

**ตรวจแบบไม่เปลี่ยน Windows:**
    .\scripts\audit-realtek-topology-sfx.ps1 -AsJson
    .\scripts\test-win10-isolated-packages.ps1 -AsJson
    .\scripts\pnp-isolated-apo-lab.ps1 -Action Status -AsJson
    .\scripts\test-win10-pnp-rollback.ps1 -AsJson

**ทดลอง Driver Store (ไม่ bind อุปกรณ์):**
    .\scripts\isolated-apo-store-lab.ps1 -Action Stage -AsJson -Confirm:$false
    .\scripts\isolated-apo-store-lab.ps1 -Action Rollback -AsJson -Confirm:$false
    .\scripts\topo-extension-store-lab.ps1 -Action Stage -AsJson -Confirm:$false
    .\scripts\topo-extension-store-lab.ps1 -Action Rollback -AsJson -Confirm:$false

**ทดลอง PnP class ของ ROOT device ที่ไม่ใช่ Realtek:**
    .\scripts\pnp-isolated-apo-lab.ps1 -Action Plan -AsJson
    .\scripts\pnp-isolated-apo-lab.ps1 -Action Install -AsJson -Confirm:$false
    .\scripts\inspect-isolated-pnp-registration.ps1 -AsJson
    .\scripts\pnp-isolated-apo-lab.ps1 -Action Rollback -AsJson -Confirm:$false

ควรใช้ managed PowerShell session สำหรับ install/rollback หากอาจเกิน
15 วินาทีและตรวจผลก่อนถือว่าสำเร็จ. ทุกคำสั่ง PnP จำเป็นต้อง Elevated.
Scripts มี journal ใน ProgramData เพื่อให้แก้ปัญหาหากคำสั่งถูกขัดจังหวะ.
ตอนจบการทดลองนี้ journal ว่าง, root device ไม่มี, oem97.inf ไม่มี.

**Local evidence (ใน build/ ที่ไม่ commit):**
- test-signed-win10-isolated\isolated-package-report.json
- test-signed-win10-isolated\topo-sfx-package-report.json
- test-signed-win10-isolated\PnpLab\pnp-lab-build-report.json
- isolated-pnp-lab\hkr-registration-evidence.json (ระหว่าง PnP active)
- isolated-pnp-lab\pnp-lab.log และ completed-pnp-lab.json
- isolated-stage-lab, topo-extension-stage-lab
- realtek-topo-sfx-offline.json
- realtek-activation-backup\20261128-154351\manifest.json

## ข้อกำหนดก่อนแตะ Realtek physical device

1. Commit/verify Native APO ที่ใช้ **distinct isolated CLSIDs**
   แล้วทดสอบ 4-class smoke + signed DLL/INF consistency;
   ป้องกัน global COM-only CLSID collision.
2. สร้าง automatic physical PnP bind/unbind rollback ที่รู้จัก ExtensionId,
   Driver Store published INF, actual SetupAPI log, KS interface original FX,
   ติดตั้ง/ลบ **เฉพาะ package ที่ตัวเองเป็นเจ้าของ** และมี watchdog
   ตรวจว่า Audiosrv/AudioEndpointBuilder/Realtek media driver ยัง OK.
3. ต้องทดสอบ rollback ของ Extension ที่ bind จริงกับอุปกรณ์สำรองหรือ
   window ที่ยอมให้เสียงสะดุดได้ก่อน. ไม่ใช้ /force, ไม่ลบ OEM driver,
   ไม่ import REG กลับแบบสุ่ม, ไม่ kill audiodg.
4. ถ้าพร้อมทดลอง physical Line In: บันทึก setupapi.dev.log/PnP event
   พร้อมตรวจ Module ที่โหลดใน audiodg, counters ของ Initialize,
   LockForProcess/APOProcess (ห้ามทำ I/O ใน RT callback), แล้วจึง
   เปรียบเทียบ waveform/RMS Bypass/Gain/EQ/Bypass ผ่าน OBS/Discord
   ที่เลือก original Line In; ระวัง Exclusive/RAW bypass.
5. ไม่ปิด Protected AudioDG หรือปล่อย test-signed artifacts เป็น production.
   ไม่มี release ที่อ้างว่าระบบ audio processing ผ่านแล้ว.

## สรุป

ยืนยันระดับ Windows 10 PnP class + HKR COM + Driver Store signed DLL
และการ rollback อุปกรณ์ทดลองจริงได้แล้ว; ยังไม่ยืนยัน Realtek physical
capture processing ผ่าน audiodg.exe.
