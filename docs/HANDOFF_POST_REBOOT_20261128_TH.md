# AuralWeaveAPO — Handoff หลังรีสตาร์ต (28 พฤศจิกายน 2026)

## UPDATE 16:08 — ROOT Extension AddComponent negative test, safe rollback

**อ่าน [WIN10_ROOT_ADDCOMPONENT_LAB_20261128_TH.md](WIN10_ROOT_ADDCOMPONENT_LAB_20261128_TH.md) ร่วมกับ [WIN10_APO_RUNTIME_PROBE_20261128_TH.md](WIN10_APO_RUNTIME_PROBE_20261128_TH.md) ก่อนทำงานต่อ**.

- ทดสอบ signed Extension บน synthetic ROOT จริงด้วย `test-root-extension-uninstall.ps1`: bind `oem102.inf`, ถอนด้วย `/delete-driver /uninstall` (ไม่มี `/force`), rollback ROOT สำเร็จ. Read-only regression `scripts/test-root-extension-rollback.ps1` **16/16 PASS**.
- ทดลอง **AddComponent เพิ่มเติม** ด้วย `AuralWeaveAPORootChildLinkLab.inf` (Extension ID ใหม่, จับคู่เฉพาะ `ROOT\AURALWEAVEAPO_PNP_LAB_20261128` เท่านั้น). WDK `InfVerif /w /u /h` ผ่าน, Catalog test-signed `Valid`. Stage isolated component `oem97.inf`; Windows ลง Extension `oem158.inf` กับ ROOT parent สำเร็จ.
- `C:\Windows\INF\setupapi.dev.log` ยืนยัน `Add Component: exit(0x00000000)` และ `Component Ids = SWC\VEN_AURA&CID_AWAPO`. **แต่ไม่พบ APO child devnode ที่คาด**; `SyntheticRootOnlyAddComponentObserved=false` = **FAIL / INCONCLUSIVE**, ห้ามสรุปว่า Component chain ทำงานครบแล้ว. Synthetic parent ไม่มี service และ PnP รายงานไม่ได้ Start (ไม่ใช่หลักฐานสาเหตุแน่ชัด).
- `scripts/test-root-addcomponent-lab.ps1` ทำ rollback ใน `finally`: ถอน `oem158.inf` แบบ `/uninstall`, ลบ ROOT parent และ `oem97.inf`, คืน journal. ผล `SafeOwnedRollbackCompleted=true`, `FinalStatus=ROLLED_BACK`. Read-only negative regression `scripts/test-root-addcomponent-rollback.ps1` **12/12 PASS** สำหรับความถูกต้องของผล FAIL + cleanup (ไม่ใช่ PASS ของ child creation).
- ตรวจ Windows จริงหลัง rollback: **ไม่มี AuralWeave driver package หรือ synthetic devnode ค้าง**, OEM Realtek `oem12/oem26/oem42/oem43` และ EFX เดิมยังอยู่, global COM-only ไม่เปลี่ยน, Protected Audio ไม่ถูกปิด, `audiodg.exe` PID 3792 ยังทำงาน แต่ **ไม่มี AuralWeaveAPO loaded / callback frames / Discord/OBS waveform proof**.
- **ห้ามใช้ `/install` Realtek Topology SFX Candidate ขณะยังไม่พิสูจน์ AddComponent child + physical rollback และ audio health**. ขั้นต่อไปต้องแก้ root child non-enumeration บนอุปกรณ์ทดสอบอีกชนิด/สภาพแวดล้อม OEM-compatible, ทดสอบ live rollback บนเครื่องทดสอบที่ยอมรับการสะดุดเสียง, แล้วค่อยตรวจ `audiodg` `APOProcess` กับ waveform ของ Line In เดิม.
- หลักฐาน local (ไม่ commit): `build/driver/root-extension-uninstall-lab/`, `build/driver/root-addcomponent-lab/`, `C:\Windows\INF\setupapi.dev.log` ประมาณ 16:07:31–16:07:42.
- โปรเจกต์นี้ **ยังไม่ใช่ AuralWeaveAPO ที่ทำงานบน Line In จริง**. `RealtekLiveAudioProcessingProven=false`.

---

## UPDATE 15:56 — HKR isolated CLSIDs + Native Runtime Probe

**อ่าน [WIN10_APO_RUNTIME_PROBE_20261128_TH.md](WIN10_APO_RUNTIME_PROBE_20261128_TH.md) ก่อนดำเนินงานต่อ**.
สถานะต่อจาก commit `21aa726`:

- Native DLL รองรับ 4 CLSID: legacy Capture/Render เดิม +
  isolated Capture `{ACE16894-1FF3-42B3-88C2-C06BCB64A44B}`,
  isolated Render `{6A4F36AC-3383-408D-9CE4-53B6C350C8AF}`.
  สอง isolated ไม่ลงทะเบียน global HKCR (COM-only เดิมคงอยู่).
- INF ใหม่ HKR และ Topology SFX อ้าง isolated CLSID; signed DLL รุ่นล่าสุด
  SHA256 `E48D77B61B1507A644E023578D578C8A96A8F59DA0EC816B4C39FBB782ABAC45`.
  InfVerif /w /u /h และ native DSP/COM smoke ผ่าน.
- เพิ่ม opt-in memory-only Runtime Probe ใน C++ สำหรับ isolated Capture:
  Initialize/LockForProcess/APOProcess/frames; synthetic counters test ผ่าน;
  มี `scripts/observe-apo-runtime.ps1` และ
  `scripts/manage-apo-runtime-probe.ps1`. Diagnostic Registry toggle
  ปัจจุบัน **ปิดและคืนค่าเดิม**.
- PnP ROOT lab signed DLL+HKR new CLSIDs พิสูจน์จริงใน Windows:
  `ROOT\AUDIOPROCESSINGOBJECT\0000`, `oem97.inf`, device-relative
  HKR Capture/Render และ signed Driver Store DLL hash ตรง.
  จากนั้น **Rollback ROOT device + oem97.inf สำเร็จ**;
  Regression หลัง rollback **12/12 PASS**.
  Safety offline/packaging regression **34/34 PASS**.
- Original Realtek EFX, OEM, COM-only, Protected Audio และ audiodg PID
  `3792` ยังเหมือนเดิม. `audiodg.exe` **ยังไม่ได้โหลด** AuralWeaveAPO,
  **ยังไม่มี audio stream processing proof** หรือ Discord/OBS waveform.
- Windows 10 shipping class guidance `SoftwareComponent` แตกต่างจาก
  isolated `AudioProcessingObject` ที่ผ่าน WDK/PnP ROOT; ยังต้องพิสูจน์
  OEM-specific binding/compatibility และ real-device rollback ก่อน install.
- ห้ามทดสอบ SFX `/install` บน physical Realtek ขณะยังไม่มี live
  audio health check กับ rollback ที่พิสูจน์ได้; ห้ามปิด Protected Audio.
- เพิ่ม read-only physical Realtek evidence:
  `scripts/prove-realtek-apo-processing.ps1` ตรวจ original Line In,
  driver/extension + audiodg counter deltas; และ
  `scripts/plan-realtek-live-activation.ps1` บันทึก OEM backups,
  PnP binding baseline, SetupAPI cursor, signed package hashes.
  ทดสอบผ่านกับ Windows จริงแล้ว โดย
  `BaselineReadyForControlledTestDesign=true`,
  **`CanBindRealtekAutomatically=false`**,
  `AudiodgActualAPOProcessObserved=false`. รายงาน local ใน
  `build/driver/realtek-apo-process-baseline.json` และ
  `build/driver/realtek-activation-readonly-plan.json`.
- ROOT-only Extension PnP bind/unbind proof (ไม่ใช่ Realtek):
  `drivers/win10/AuralWeaveAPORootExtensionLab.inf` จับคู่เฉพาะ
  `ROOT\AURALWEAVEAPO_PNP_LAB_20261128` ได้ test-signed Catalog valid,
  InfVerif /w/u/h ผ่าน. `test-root-extension-uninstall.ps1 -Action Run`
  bind extension ใน Windows เป็น `oem102.inf` บน synthetic ROOT แล้ว
  ถอน `/uninstall` และลบ ROOT/journal สำเร็จ; OEM EFX เดิมครบ.
  **`PhysicalRealtekExtensionRollbackProven=false`**. ไม่ใช้คำสั่งนี้
  บน Realtek physical endpoint; ดู log ใน
  `build/driver/root-extension-uninstall-lab/`.

---

## UPDATE — Windows 10 AudioProcessingObject-class INF และ PnP ROOT Lab (15:38–15:50)

อ่านรายละเอียดผลทดลอง **[WIN10_ISOLATED_APO_PNP_20261128_TH.md](WIN10_ISOLATED_APO_PNP_20261128_TH.md)**
ก่อนทำต่อ. ช่วงนี้ได้พัฒนาและทดสอบบน Windows 10 build 19045 จริง:

- สร้าง INF ใหม่ Class=AudioProcessingObject, ClassGuid
  {5989fce8-9cd0-467d-8a6a-5419e31529d4}, device-relative HKR
  สำหรับ Capture/Render COM/APO; WDK InfVerif /w /u /h ผ่าน และ
  Inf2Cat + Test-signed Catalog/DLL Valid. เดิม SoftwareComponent+HKCR
  ยังไม่ผ่าน modern isolation rules.
- สร้าง Realtek Topology SFX Candidate เฉพาะ RtLineInTopo_C3 ให้เพิ่ม
  StreamEffectClsid PID13 แบบ APPEND กับ SFX DEFAULT/SPEECH PID5 แบบ
  NOCLOBBER, ไม่เขียนทับ OEM EFX PID15/EFX processing modes PID7.
  **ยังไม่ได้ bind Realtek**; เป็นเพียง candidate ที่ผ่าน syntax/signability.
- ทดสอบ stage/rollback Component INF และ Topology SFX INF ผ่าน Driver Store
  จริงโดยไม่มี /install; หลังทดสอบลบ published oem97.inf ทั้งหมดที่เป็น
  ของการทดลอง.
- สำรอง OEM ครบ **oem12.inf (Realtek extension), oem26.inf (A-Volute
  extension), oem42.inf (Realtek media), oem43.inf (Realtek APO)** พร้อม
  registry original Line In/KS Topology และ SHA256 ใน local build\driver.
- สร้าง synthetic PnP ROOT lab HWID
  ROOT\AURALWEAVEAPO_PNP_LAB_20261128 (ไม่แตะ physical Realtek).
  devcon install สำเร็จ, Device InstanceId คือ ROOT\AUDIOPROCESSINGOBJECT\0000
  และ published INF คือ oem97.inf. ยืนยันผ่าน PnP driver key
  {5989fce8-9cd0-467d-8a6a-5419e31529d4}\0001 ว่ามี
  **device-scoped HKR COM + AudioEngine registration จริง**
  และ InprocServer32 ชี้ DLL ที่เซ็นทดสอบใน Windows DriverStore
  (Authenticode Valid; hash ตรง). Capture และ Render ผ่านทั้งคู่.
- ทดสอบถอน PnP ROOT device และลบเฉพาะ package ที่เป็นเจ้าของสำเร็จ.
  **ผลหลังทดสอบ:** ไม่มี synthetic devnode, ไม่มี oem97.inf ค้าง,
  ไม่มี journal ค้าง, COM-only เดิม hash/owner unchanged, Original Realtek
  EFX ไม่เปลี่ยน, audiodg.exe PID 3792 ยังคงทำงาน.
- Regression ใหม่ **27/27 PASS**; PnP HKR/signature/rollback **11/11 PASS**;
  รุ่นเก่า **13/13 PASS**, DSP/64-stage RNNoise/native COM synthetic tests PASS.
- **ยังไม่พิสูจน์เสียงผ่าน audiodg.exe / OBS / Discord** และยังไม่ติดตั้ง
  Realtek SFX extension แบบ live. ต้องทำ distinct isolated CLSID separation
  กับ Native DLL, physical bind/unbind rollback/health gate และ live
  APOProcess waveform comparison ให้สำเร็จก่อน. ห้ามอ้างว่าเสร็จ.
- ระหว่างช่วงทดลองพบ working-tree edits ใน
  src/AuralWeave.APO/AuralWeaveAPO.cpp และ apo_smoke.cpp ซึ่งเพิ่ม
  isolated CLSIDs ใหม่ แยกจาก legacy COM-only; **อย่า overwrite**
  การเปลี่ยนแปลงเหล่านั้นโดยไม่ตรวจสถานะ Git อีกครั้ง.
- Scripts ใหม่อยู่ใน scripts\build-isolated-win10-apo-package.ps1,
  build-topo-sfx-package.ps1, audit-realtek-topology-sfx.ps1,
  isolated-apo-store-lab.ps1, topo-extension-store-lab.ps1,
  backup-realtek-activation.ps1, test-win10-isolated-packages.ps1,
  build-isolated-apo-pnp-lab.ps1, pnp-isolated-apo-lab.ps1,
  inspect-isolated-pnp-registration.ps1,
  test-win10-pnp-rollback.ps1.

**Next gate:** ตรวจ native isolated CLSID และเซ็น DLL รุ่นที่รองรับ,
ตรวจ INF และ signed package ให้ตรงกับ CLSID ใหม่, สร้าง host/COM live
activation evidence + rollback จริงสำหรับ physical Realtek แต่ยังไม่
เสี่ยง install ขณะเสียงกำลังใช้งานโดยไม่รู้ recovery path.

---


## UPDATE — การทดลอง Windows 10 จริงหลัง Handoff (15:27–15:33)

รายละเอียดและหลักฐาน: [WIN10_DRIVER_STORE_COM_LAB_20261128_TH.md](WIN10_DRIVER_STORE_COM_LAB_20261128_TH.md)

**ทำจริงแล้วและตรวจซ้ำ:** เพิ่มสคริปต์ audit Windows 10/COM ownership/WDK,
Driver Store stage+rollback, COM-only handoff rehearsal+emergency recovery และ
read-only 13-check regression. Windows รับ signed APO **Component INF**
เข้า Driver Store เป็น oem97.inf โดยไม่ใช้ /install และถอน oem97.inf
กลับได้จริง (ทดสอบครบสองรอบรวมรอบแก้ crash recovery). ไม่ลง Realtek
SFX Candidate, ไม่ bind เสียง, ไม่แก้ oem42/oem43 และไม่เปลี่ยน OEM FX.

- COM-only เดิม (unsigned DLL) มี CLSID ที่ชนกับ INF จริง; ownership
  manifest และ hash ตรงกัน. ได้ถอนทะเบียน-ลงทะเบียนคืนจาก backup ของจริง
  ใน managed PowerShell process, คืน DLL hash กับ manifest เดิมตรงกัน.
  มี recovery script หลังตรวจพบ launcher timeout ระหว่างการทดลองแรก.
- Windows 10 Component INF ยังไม่ผ่าน WDK InfVerif /w: error
  1320,1321,2660,2661 (legacy HKCR). SFX Candidate INF ผ่าน syntax
  แต่ไม่มี pin/mode association ที่พิสูจน์ runtime.
- Regression ล่าสุด 13/13 PASS; Original Realtek vendor Composite EFX
  ที่ endpoint และ topology เหมือนเดิม, RtLineInWave_C3 FX\0 ยังไม่มี,
  Driver Store ไม่มี AuralWeave component INF ค้าง, COM-only เดิมกลับมาครบ,
  audiodg.exe PID 3792 ยังไม่โหลด DLL และยังไม่มี APOProcess proof.
- **MayBindRealtekDriver=false**; **LiveAudioVerified=false**.
  ห้ามสรุปว่า Discord/OBS ผ่าน Filters จนกว่าจะติดตั้งแบบ bind/rollback
  ที่ปลอดภัยและวัดเสียงจริงได้.
- Scripts: scripts/audit-win10-apo-deployment.ps1,
  scripts/component-driver-store-lab.ps1,
  scripts/rehearse-com-only-handoff.ps1,
  scripts/recover-com-only-handoff.ps1,
  scripts/test-win10-deployment-gates.ps1.
- Local evidence (ไม่ commit): build/driver/test-signed-win10/audit-after-reboot.json,
  build/driver/local-stage-lab/, build/driver/local-com-lab/.
- **งานถัดไป:** พิสูจน์ Win10 Component INF COM resolution กับ Driver Store,
  KS pin association / OEM coexistence, สร้าง live bind/unbind rollback ที่
  รับ audio interruption อย่างควบคุมได้, ต่อด้วย audiodg callback counters
  และ OBS/Discord Gain/Bypass waveform comparison. ไม่ปิด Protected Audio.

---


**นี่คือสถานะล่าสุดหลังรีบูตที่ตรวจบนเครื่องจริง** เอกสาร IMPLEMENTATION_HANDOFF.md เดิมเก็บประวัติหลายช่วงและมีข้อมูลเก่าบางจุด เช่น การรอเปิด Test Mode และการไม่มีใบรับรอง อย่ายึดข้อความเก่าแทนผลตรวจล่าสุดในไฟล์นี้

## เป้าหมาย

Discord/OBS เลือก Line In (Realtek(R) Audio) ตัวเดิม และรับเสียงที่ผ่าน Native Filters ของ AuralWeaveAPO ใน Windows Audio Engine จริง ไม่ใช้ Virtual Audio Device ที่ต้องเปลี่ยน Input; เพิ่ม/ลบ/แก้ไขและ Enable แยกตาม Endpoint ใน WPF GUI; รักษา Realtek EFX เดิมไว้

Repo: https://github.com/funggier/AuralWeaveAPO
Local: T:\Space\Projects\ProjectsProgram\AuralWeaveAPO
Branch: main; HEAD ก่อน Handoff: 528851dcdc23fa79337ac6916a513e9a4dd02f46
CI HEAD ก่อน Handoff: https://github.com/funggier/AuralWeaveAPO/actions/runs/46124583512 — success
Original AuralWeave: T:\Space\Projects\ProjectsProgram\AuralWeave (โปรเจกต์เสร็จแล้ว อย่าแก้โดยไม่จำเป็น)

## ผลหลังรีสตาร์ต (ยืนยันจากเครื่อง)

- Windows 10 Pro 22H2 x64 build 19045
- LastBootUpTime: 2026-11-28 15:13:12 Asia/Bangkok
- BCD TestSigning=Yes; Secure Boot เคยตรวจ False
- CURRENT kernel NtQuerySystemInformation(SystemCodeIntegrityInformation 103) CodeIntegrityOptions=0x00202203: TESTSIGN 0x2 = ACTIVE
- RunningKernelTestSigningActive=True; RebootRequiredToActivate=False
- Audiosrv และ AudioEndpointBuilder = Running
- Original Realtek Composite EFX {AB3B404A-B18F-4b4f-B91F-77F2DE95EB18} ยังอยู่
- Local test cert มีและ trusted, DLL + Catalog สองชุด Authenticode=Valid
- Driver OEM และการตั้งค่าก่อนทดลองสำรองแล้ว
- preflight: EligibleForControlledDriverInstallAttempt=True (หมายถึง gate เบื้องต้นผ่าน ไม่ใช่รับประกันความปลอดภัยในการติดตั้ง)
- COM-only CaptureApoRegistered=True แต่ CaptureComponentInstalled=False
- AudioEngineDriverAssociationConfigured=False
- ApoDllModuleLoadedInAudiodg=False
- WindowsEngineActivationVerified=False, RealTimeProcessingConfirmed=False
- SelectedOriginalInputCanBeProcessedNow=False
- ProtectedAudioDGTestBypass=NOT_SET (ไม่มีการปิด Protected Audio)
- **ยังไม่มี INF ใหม่ติดตั้งเข้ากับ Realtek หรือเสียงผ่าน APO จริง**

## โปรแกรมและฟังก์ชันที่ทำแล้ว

- Self-contained Desktop AuralWeaveAPO v0.2.0, Setup/Repair/Uninstaller โดย Inno Setup
- App: C:\Program Files\AuralWeaveAPO\Settings\AuralWeaveAPO.exe
- Existing developer COM-only DLL: C:\Program Files\AuralWeaveAPO\AuralWeaveAPO.dll (ไม่ใช่ DLL เซ็นทดสอบใน staging)
- Native Capture/Render COM APO + Windows 10 IAudioSystemEffects2
- Native filter chain 64 ขั้นตอน แยกค่า/ลำดับและ duplicate filters
- Gain/Gate/EQ 3/5/7/Compressor/Limiter/RNNoise Standard
- RNNoise ทดสอบ 192 kHz stereo; synthetic COM/DSP ผ่าน
- WPF editor per-endpoint/Enable/Back/System Tray
- VST2/VST3 host แยกโปรเซสสร้างและคอมไพล์ได้ แต่ realtime IPC กับ APO ยังไม่เสร็จ

## อุปกรณ์เป้าหมายและ Vendor EFX

Capture MMDevice:
SWD\MMDEVAPI\{0.0.1.00000000}.{D0A27F27-8F54-4DA7-9CBB-B30667915E18}

Realtek HDAUDIO\FUNC_01&VEN_10EC&DEV_0897&SUBSYS_18491897&REV_1004
Driver 6.0.9879.1 (oem42.inf)
Realtek Effects Component oem43.inf (Windows 10 SoftwareComponent + legacy HKCR)
KSCATEGORY_AUDIO {6994AD04-93EF-11D0-A3CC-00A0C9223196}
KS Wave reference RtLineInWave_C3 (เดิมไม่มี FX\0)
KS Topology reference RtLineInTopo_C3 มี vendor Composite EFX ดังข้างบน
Windows DisableSysFx=0
ก่อนหน้านี้การเปิด shared WASAPI capture พบ AUDCLNT_E_DEVICE_IN_USE; อย่า kill โปรแกรมที่กำลังใช้เสียงเพื่อแก้ขัด

## ทรัพยากร Test Signing — อยู่เฉพาะเครื่อง ห้ามเผยแพร่เป็น Production

Subject: CN=AuralWeaveAPO Local Test Signing
Thumbprint: CE513673FC76EDB2A6E67A96A63554D803E4CCCF
RSA 3072 / SHA256 / Private key NonExportable ใน LocalMachine\My
Public cert ใน LocalMachine\Root + TrustedPublisher
อย่า export/commit PFX หรือ private key

ทดสอบและเซ็นสำเร็จแล้วใต้:
T:\Space\Projects\ProjectsProgram\AuralWeaveAPO\build\driver\test-signed-win10\

- Component\AuralWeaveAPOComponent.inf
- Component\AuralWeaveAPO.dll — Signed Valid
- Component\AuralWeaveAPO.cat — Signed Valid
- RealtekSfxCandidate\AuralWeaveAPORealtekSfxCandidate.inf
- RealtekSfxCandidate\AuralWeaveAPORealtekSfxCandidate.cat — Signed Valid
- signing-report.json
- AuralWeaveAPO-local-test-public.cer — public only

ขั้นตอนเซ็นใน scripts\sign-test-driver-packages.ps1:
copy DLL -> sign DLL -> Inf2Cat (hash of signed DLL) -> sign CAT -> verify
**ลายเซ็นทดสอบใน local trust ไม่ใช่ WHQL/production และยังไม่พิสูจน์ว่า Protected AudioDG โหลด APO ได้**

## INF และความเสี่ยงที่ต้องตรวจต่อ

drivers\win10\AuralWeaveAPOComponent.inf:
SoftwareComponent; legacy HKCR COM/AudioEngine registration; Inf2Cat Windows10 ผ่าน แต่ modern InfVerif /w ไม่ผ่านบางกฎ HKCR isolation. OEM Realtek oem43.inf ก็ใช้ HKCR legacy; ไม่ได้แปลว่า INF ของเราพร้อม Production.

drivers\win10\AuralWeaveAPORealtekSfxCandidate.inf:
เฉพาะ Realtek HWID, AddInterface ต่อ RtLineInWave_C3, Composite SFX append flag 0x00010008, DEFAULT/SPEECH modes; ไม่แก้ OEM Topology EFX. InfVerif + Inf2Cat ผ่าน Syntax/Signability แต่ยังไม่ทดสอบ runtime PnP/KS effects/RAW mode.

drivers\win11\AuralWeaveAPOComponent.inf เป็น Win11 class เท่านั้น ไม่ใช่ของ Windows 10

**สำคัญ:** ระบบลงทะเบียน COM-only CLSID เดิมอยู่แล้ว! การติดตั้ง Component INF ที่อาจลงทะเบียน CLSID เดียวกันต้องตรวจ Registry ownership / DLL path และออกแบบ Unregister/Restore ก่อน เพื่อไม่ทำให้ Windows ชี้ไปยัง DLL ที่ผิดหรือถอนออกแล้วทำเสียงหาย

## Backup ที่ทำไว้

build\driver\test-signed-win10\rollback-backup\

- oem42\ — Export original Realtek media driver
- oem43\ — Export original Realtek Audio Effects Component
- linein-fxproperties-original.reg
- realtek-linein-topology-fx-original.reg

สิ่งเหล่านี้เป็น Snapshot/หลักฐานสำหรับกู้คืน ไม่ใช่ Rollback อัตโนมัติที่ผ่านการทดสอบ ห้าม reg import ทับข้อมูลใหม่อย่างไม่ตรวจสอบ

## สิ่งที่ต้องทำต่อในแชตใหม่

1. เปิด Repo จริงและอ่าน Handoff นี้ ตรวจ Git Status และสถานะ Windows ล่าสุดก่อนทำอะไร
2. ตรวจ Win10 Component INF เรื่อง HKCR, Driver Store, SoftwareComponent registration; ตรวจ COM-only CLSID ownership ที่อาจชนกัน
3. สร้างและทดสอบ install/uninstall/rollback แบบ ownership-aware ที่ log ทุกขั้น หยุดเมื่อพบ EFX OEM เปลี่ยน ไม่ลบ OEM driver
4. ทบทวน Realtek SFX AddInterface และ KS association ให้แน่ใจว่าการติดตั้งไม่เขียนทับ EFX เดิม; เตรียมเครื่องหรืออุปกรณ์สำรองสำหรับกู้คืนหากเสียง Realtek ตัด
5. หากผ่าน gate ด้านบนและผู้ใช้พร้อมรับผลกระทบเสียงชั่วคราว ค่อยทดลอง Stage/Install test-signed component และ extension โดยตรวจ pnp/SetupAPI ผลจริง; ไม่สั่ง restart Windows/audio แบบพลการ
6. หลังเริ่มโหลดได้ ตรวจ audiodg module และ APOProcess callbacks, บันทึก Gain/Bypass comparison จาก Line In ตัวเดิมใน OBS/Discord; วัดเสียง, latency, dropouts; ระวัง RAW/Exclusive bypass
7. หาก Protected Audio ไม่ยอมโหลดแม้ TESTSIGN active ให้ตรวจ ETW/CodeIntegrity logs ก่อน ไม่ปรับ DisableProtectedAudioDG แบบไม่แจ้ง
8. หลังพิสูจน์จริงจึงรวม Driver Installer/Repair/Uninstall เข้า workflow ของ Desktop และพัฒนา VST Host realtime IPC

คำสั่งตรวจ (read only) จาก Elevated PowerShell ที่ Repo:
    .\scripts\check-running-testsigning.ps1
    .\scripts\preflight-test-driver-install.ps1
    .\scripts\check-audio-engine.ps1 -AsJson
    .\scripts\register-com-only.ps1 -Action Status -AsJson

คำสั่ง build/sign เมื่อมีการเปลี่ยน DLL:
    .\scripts\build-apo.ps1
    .\scripts\sign-test-driver-packages.ps1

## สิ่งที่ห้ามอ้างว่าทำสำเร็จ

- INF2CAT/InfVerif/COM synthetic test/Valid Catalog ไม่เท่ากับเสียง Line In ผ่าน APO
- Test Mode ไม่ได้หมายความว่า protected audiodg ยอมรับ DLL ทุกตัว
- ห้ามแตะ OEM Realtek Composite EFX แบบสุ่ม; ห้ามปิด Protected Audio หรือฆ่า audiodg เพื่อให้ดูเหมือนสำเร็จ
- ห้าม commit private key หรือ test-signed binary ใน GitHub Releases เป็น production
- ห้ามเปลี่ยนจากเป้าหมาย original Line In ไป Virtual Device โดยไม่ปรึกษาผู้ใช้

## Success Criteria

Discord/OBS เลือก original Realtek Line In; Windows loads correct capture APO; Enable และ Gain/EQ เปลี่ยน waveform ที่ app ได้รับจริง, Bypass คืนเสียงเดิม; OEM effect ไม่เสีย; Rollback ผ่าน; ไม่มี abnormal dropouts และ audio engine crash
