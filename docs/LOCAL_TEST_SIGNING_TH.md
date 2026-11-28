# POST-REBOOT VERIFIED UPDATE — 28 NOV 2026

User restarted Windows. Kernel Code Integrity is now 0x00202203, TESTSIGN bit 0x2 ACTIVE. Preflight=true; signatures and Realtek backups valid; no AuralWeaveAPO component installed, no driver association, no audiodg activation. Read [post-reboot handoff](HANDOFF_POST_REBOOT_20261128_TH.md) for current next steps. Below is the historical signing/setup record written BEFORE the reboot.

---

# Windows 10 local test signing and rollback preparation

Date: 28 November 2026.

## Verified machine

- Windows 10 Pro 22H2, build 19045, user-enabled BCD TESTSIGNING=Yes.
- Secure Boot=False.
- Read-only NT query for current kernel CodeIntegrityOptions returned
  0x00002001 (TESTSIGN bit 0x2 is NOT active). **Reboot is required**.
- No reboot or Windows Audio service restart was initiated.

## Local test certificate actually created

- Subject: CN=AuralWeaveAPO Local Test Signing
- Thumbprint: CE513673FC76EDB2A6E67A96A63554D803E4CCCF
- RSA 3072, SHA256, expires after six months.
- Nonexportable private key stored only at LocalMachine\My.
- Public certificate imported to LocalMachine\Root and
  LocalMachine\TrustedPublisher on this development machine.
- Local public .cer file is under the gitignored build directory.
  No PFX or private key was exported and nothing was pushed to GitHub.

## Signed and verified Windows 10 packages

Script `scripts/sign-test-driver-packages.ps1`.

- `build/driver/test-signed-win10/Component/AuralWeaveAPO.dll` — valid
  embedded local-test Authenticode signature.
- `build/driver/test-signed-win10/Component/AuralWeaveAPO.cat` — valid
  test catalog signature.
- `build/driver/test-signed-win10/RealtekSfxCandidate/AuralWeaveAPORealtekSfxCandidate.cat`
  — valid test catalog signature.

Signing order: copy DLL into isolated staging -> sign DLL -> Inf2Cat
generates hashes of signed DLL -> sign catalogs -> SignTool /pa verify.
No online timestamp is present; NOT a production/WHQL signature.
The original DLL and live installed COM-only DLL were not overwritten.

## Rollback preparation actually completed

Under `build/driver/test-signed-win10/rollback-backup/`:

- Original OEM Realtek media driver oem42.inf exported using pnputil.
- Original Realtek Audio Effects Component oem43.inf exported.
- Original Line In MMDevice FxProperties exported (read only).
- Original Realtek KS topology FX values exported (read only).

These snapshots are recovery evidence, not a tested automatic driver
rollback procedure. Do not blindly merge registry exports after a newer
driver has changed the hardware state.

## Checks before attempting live driver deployment

    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\check-running-testsigning.ps1
    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\preflight-test-driver-install.ps1
    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\check-audio-engine.ps1 -AsJson

Current readiness: false ONLY at the preflight stage because current
kernel TESTSIGN is inactive. Even after reboot, the driver still needs
separate Windows 10 INF compatibility tests and protected audiodg
verification. The Realtek SFX INF remains an unproven runtime candidate.

The test signature and TESTSIGNING do not necessarily make a user-mode
APO load inside protected audiodg.exe. Microsoft warns against incompatible
APO manifests and protected-audio restrictions. This APO uses /MANIFEST:NO,
and `DisableProtectedAudioDG` was NOT changed.

## Cleanup after all experimental drivers have been removed

Turn test signing off and reboot as administrator:

    bcdedit /set testsigning off

After driver removal, remove ONLY the specific local test certificate
from machine TrustedPublisher, Root and My stores:

    $thumb='CE513673FC76EDB2A6E67A96A63554D803E4CCCF'
    Remove-Item ("Cert:\LocalMachine\TrustedPublisher\"+$thumb)
    Remove-Item ("Cert:\LocalMachine\Root\"+$thumb)
    Remove-Item ("Cert:\LocalMachine\My\"+$thumb)

Do not remove test trust while its drivers are still installed.
The test certificate is not suitable for use outside the development PC.

Official documentation:
https://learn.microsoft.com/en-us/windows-hardware/drivers/install/the-testsigning-boot-configuration-option
https://learn.microsoft.com/en-us/windows-hardware/drivers/develop/preparing-a-computer-for-manual-driver-deployment
https://learn.microsoft.com/en-us/windows/win32/api/winternl/nf-winternl-ntquerysysteminformation
https://learn.microsoft.com/en-us/windows-hardware/drivers/audio/implementing-audio-processing-objects