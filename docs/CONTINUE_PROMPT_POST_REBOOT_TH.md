# พรอมต์สำหรับแชตใหม่ — AuralWeaveAPO หลังรีสตาร์ต

ทำโปรเจกต์ AuralWeaveAPO ต่อจาก Repository จริงที่ T:\Space\Projects\ProjectsProgram\AuralWeaveAPO และ GitHub funggier/AuralWeaveAPO

**ก่อนทำอะไร ให้อ่านไฟล์ล่าสุด docs/HANDOFF_POST_REBOOT_20261128_TH.md และตรวจ Git/Windows state จริงอีกครั้ง** อย่ายึดประวัติเก่าใน IMPLEMENTATION_HANDOFF.md แทนสถานะหลังรีสตาร์ต

ผู้ใช้รีสตาร์ต Windows 10 แล้วและยืนยัน Kernel TESTSIGNING active: CodeIntegrityOptions=0x00202203. Local test signing RSA3072 certificate CN=AuralWeaveAPO Local Test Signing อยู่ในเครื่องและ trust ผ่าน. Test-signed APO DLL + Win10 Component CAT + Realtek SFX Candidate CAT ทั้งหมด Valid. Realtek driver oem42.inf และ OEM Effects Component oem43.inf พร้อม backup Registry ถูกสำรองไว้แล้วใน build/driver/test-signed-win10/rollback-backup. Driver preflight EligibleForControlledDriverInstallAttempt=true

**แต่ไม่มี INF ของ AuralWeaveAPO ติดตั้งเข้ากับ Realtek จริง!** AudioEngineDriverAssociationConfigured=false, ApoDllModuleLoadedInAudiodg=false, CaptureComponentInstalled=false. อย่าอ้างว่าเสียงผ่าน Filter แล้ว

เป้าหมาย: Discord/OBS ยังคงเลือก Line In (Realtek(R) Audio) ตัวเดิม แต่ประมวลผลผ่าน APO ใน audiodg.exe ตาม Filter Chain ของ AuralWeaveAPO ให้ทำงานจริง ไม่ใช้ Virtual Device แทนเป้าหมาย และรักษา OEM Realtek EFX {AB3B404A-B18F-4b4f-B91F-77F2DE95EB18}

ลงมือทำงานต่ออย่างเป็นขั้นตอนบนโค้ดจริง:
1. ตรวจ Win10 Component INF แบบ SoftwareComponent/legacy HKCR, ปัญหาความเข้ากันได้กับ WDK รุ่นใหม่ และการชน COM-only CLSID เดิมก่อนจะติดตั้ง
2. ตรวจ KS Wave RtLineInWave_C3 กับ Realtek SFX Candidate INF ที่ใช้ append Composite SFX, ไม่แทนที่ EFX เดิม
3. พัฒนาและทดสอบ Installer/Uninstaller/Rollback ที่รักษา Vendor EFX และ log ทุกขั้น; staged test signatures มีพร้อมแล้ว
4. เมื่อ deployment path ผ่านข้อกำหนดความปลอดภัย จึงทดลองผูก APO กับอุปกรณ์จริงและพิสูจน์ audiodg process, APOProcess callback, Gain/Bypass, เสียงใน Discord/OBS และความเสถียร
5. อย่า restart เสียง/ไดรเวอร์หรือปิด Protected Audio โดยไม่จำเป็น; ถ้าจำเป็นต้องตัดเสียงหรือ reboot ให้บอกผลกระทบก่อน; อย่าลบหรือแก้ repo AuralWeave ต้นฉบับ
6. Commit/Push การพัฒนาและอัปเดต Handoff ด้วยสถานะที่ผ่านการยืนยันจริง

อ่าน docs/LOCAL_TEST_SIGNING_TH.md, docs/DRIVER_ENGINEERING_STATUS.md, docs/REALTEK_LINEIN_CONCLUSION_TH.md เพิ่มตามความจำเป็น และใช้ scripts/check-running-testsigning.ps1, preflight-test-driver-install.ps1, check-audio-engine.ps1 -AsJson ตรวจสถานะก่อนทำงาน

ดำเนินงานจริงให้มากที่สุดในแชตนี้ อย่าหยุดแค่เขียนแผนและอย่าเรียกสำเร็จจนกว่าเสียงจาก original Line In จะผ่าน APO ที่เปิดใช้งานจริง
