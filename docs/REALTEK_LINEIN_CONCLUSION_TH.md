# บทสรุป AuralWeaveAPO บน Realtek Line In (2026-11-28)

## ผลการพิสูจน์

**เทคนิค Custom APO ใช้งานได้ใน Windows แต่ AuralWeaveAPO ยังไม่ได้
ทำงานใน Windows Audio Engine บน Realtek Line In เครื่องนี้**

ปัญหาที่เหลือไม่ใช่ Filter Chain: Native DSP และ RNNoise ได้ผ่านการทดสอบ
รวมถึง 192000 Hz stereo แล้ว แต่การติดตั้ง Windows Audio APO ให้ทำงาน
กับอุปกรณ์จริง ต้องมีแพ็กเกจไดรเวอร์ที่ลงลายเซ็นถูกต้องและผ่าน
การทดสอบ/ตรวจการเชื่อมโยง Kernel Streaming.

## ข้อมูลที่ตรวจจากเครื่องจริง (อ่านอย่างเดียว)

- Windows 10 Pro 22H2 x64 Build 19045
- Realtek(R) Audio driver 6.0.9879.1; oem42.inf
- HDAUDIO\FUNC_01&VEN_10EC&DEV_0897&SUBSYS_18491897&REV_1004
- KSCATEGORY_AUDIO: {6994AD04-93EF-11D0-A3CC-00A0C9223196}
- Enabled KS Wave: `RtLineInWave_C3` — ไม่มี FX\0 อยู่เดิม
- Enabled KS Topology: `RtLineInTopo_C3` — มี Realtek Composite EFX
  `{AB3B404A-B18F-4b4f-B91F-77F2DE95EB18}` เป็น REG_MULTI_SZ
- โหมดใน Realtek EFX: DEFAULT, SPEECH
- ค่า DisableSysFx ของ Line In = 0 (เปิดใช้ System Effects)
- DisableProtectedAudioDG = NOT_SET (ไม่ได้ปิด Protected Audio)
- AuralWeaveAPO DLL และ Catalog ทั้งหมดที่สร้างยัง NotSigned
- ไม่มี Code Signing certificate ที่มี private key ใน certificate stores
- COM และ DSP tests ผ่าน แต่ AuralWeaveAPO.dll ไม่ได้โหลดใน audiodg.exe
  และไม่มี Driver Association ที่ผ่านการยืนยัน

## ต้นแบบ INF ที่พบทางเดินอย่างมีหลักฐาน

ไฟล์: `drivers/win10/AuralWeaveAPORealtekSfxCandidate.inf`

ใช้ Windows 10 Extension INF ของ Realtek ฮาร์ดแวร์เฉพาะเครื่องนี้,
AddInterface สำหรับ KSCATEGORY_AUDIO reference `RtLineInWave_C3`
และเพิ่ม Composite Stream Effect (SFX) ด้วย flag `0x00010008`
(REG_MULTI_SZ + APPEND) โดยประกาศเฉพาะ DEFAULT/SPEECH mode.

*ไม่เขียนทับ* Realtek EFX ซึ่งอยู่ใน Topology; ไม่แตะค่าด้านเสียงจริง.
แนวทาง SFX เป็นไปได้ตามสถาปัตยกรรม Microsoft แต่ INF pass
ไม่พิสูจน์ว่า PnP/audio engine จะโหลด SFX เพิ่มหรือว่า
Discord/OBS จะใช้งานผ่าน SFX ใน mode ของแต่ละโปรแกรม.

คำสั่งตรวจแบบไม่ติดตั้ง:

    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\verify-realtek-sfx-candidate.ps1

ผลที่ได้: InfVerif /w = 0; Inf2Cat /os:10_VB_X64 = 0;
ไม่มี error/warning; Realtek EFX เหมือนเดิม; Catalog ไม่ได้ลงลายเซ็น;
ไม่มีการติดตั้ง INF; LiveActivation = false.
**DO NOT INSTALL แพ็กเกจทดลองนี้ลงเครื่องที่กำลังใช้เสียง.**

Windows 10 APO Component INF แบบ SoftwareComponent ยังต้องผ่าน
workflow ตรวจสอบสำหรับ Windows 10 ที่ถูกต้อง เนื่องจาก
WDK รุ่นใหม่แจ้งปัญหา HKCR legacy registration; Realtek OEM INF
ที่มีลายเซ็นใช้งานอยู่ก็ใช้ HKCR รุ่นเก่าเช่นเดียวกัน.
Inf2Cat pass ไม่เท่ากับ Production certification.

## ขอบเขตที่ไม่สามารถแก้ด้วยโค้ดอย่างเดียวตอนนี้

การลงลายเซ็น Driver และ APO ให้ Windows ยอมรับใน protected audio
เป็นข้อกำหนดภายนอก ไม่มีใบรับรองหรือช่องทางลงนามที่ใช้งานได้ในเครื่องนี้.
ขั้น Production ยังต้องมีการตรวจเงื่อนไข Microsoft Hardware Dev Center
ตามประเภทการลงนาม/การจัดจำหน่ายของแพ็กเกจ.

Self-signed certificate แบบทดสอบ, Test Signing หรือ
DisableProtectedAudioDG=1 ไม่ใช่หลักฐานว่าใช้งานได้ตามปกติและ
ไม่ใช่ทางเลือกที่เราจะใช้กับระบบเสียงของคุณ.

สิ่งที่ต้องพิสูจน์หลังมีช่องทางลงนาม:
1. Windows 10 component + extension INF ลงนามถูกต้อง.
2. ผูก KS Wave/Topo และ coexist กับ Realtek EFX บนอุปกรณ์สำรอง
   พร้อมถอน/rollback ที่ทดสอบแล้ว.
3. audiodg.exe โหลด APO และเรียก LockForProcess / APOProcess จริง.
4. เลือก Line In ตัวเดิมใน OBS/Discord และเสียงผ่าน Gain/EQ
   ต่างจาก Bypass อย่างวัดได้.
5. ไม่มี dropout จากกรอบการทดสอบที่กำหนด.
6. รองรับ RAW/exclusive modes ตามข้อจำกัด Windows; SFX อาจถูกข้าม
   บน RAW capture stream.
7. ทำ Driver Installer/Repair/Uninstall แยกจาก Desktop Installer.
8. VST2/VST3 แบบ isolated host + realtime IPC ยังไม่เสร็จ.

**สถานะปัจจุบัน = DSP ผ่าน + แนวทาง SFX ผ่านตรวจ INF แต่ยังไม่สามารถ
ประมวลผล Line In ของ Realtek จริงใน Windows ได้.**

หากต้องการให้เสียงจากทุกแอป รวม RAW ผ่าน Filter ในทันที
รูปแบบ Virtual Audio Driver เป็นทางเลือกอื่นแต่ทำให้แอปต้องเปลี่ยน
อุปกรณ์ที่เลือก ซึ่งไม่ใช่เป้าหมายหลักของ AuralWeaveAPO.

## Microsoft documentation

- https://learn.microsoft.com/en-us/windows-hardware/drivers/audio/audio-processing-object-architecture
- https://learn.microsoft.com/en-us/windows-hardware/drivers/audio/implementing-audio-processing-objects
- https://learn.microsoft.com/en-us/windows-hardware/drivers/dashboard/deploying-audio-processing-objects
- https://learn.microsoft.com/en-us/windows-hardware/drivers/audio/pkey-compositefx-streameffectclsid
- https://learn.microsoft.com/en-us/windows-hardware/drivers/install/inf-addreg-directive
- https://learn.microsoft.com/en-us/windows-hardware/drivers/develop/signing-a-driver-for-public-release
