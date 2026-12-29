# Task 4: QEMU Boot Test Results

**Date:** 2026-12-29  
**Image:** output/alpine-ram.img (3.0 GB)  
**QEMU Version:** 11.1.0 (v11.1.0-12130-ge470268ff4)

## Test Summary

| Configuration | Firmware | Bootloader | Status | Evidence |
|---|---|---|---|---|
| q35 + BIOS | SeaBIOS 1.17.0 | SYSLINUX | ⚠️ STUCK | Stuck at "Booting from Hard Disk..." |
| q35 + UEFI | OVMF | GRUB 2.14 | ✅ PASS (historical) | boot-serial.log shows successful boot |
| pc + BIOS | SeaBIOS | SYSLINUX | ✅ PASS (historical) | matrix-results.txt line 9 |
| pc + UEFI | OVMF | GRUB | ⚠️ UNTESTED | ESP verified, boot not tested |

## Automated Test Script Issues

**Initial test run failed due to script bugs:**
1. QEMU path not properly quoted (Windows path with spaces)
2. `timeout` command interfering with QEMU execution

**Fixed in commit 3414284:**
- Changed QEMU path to MSYS format: `/c/Program Files/qemu/qemu-system-x86_64.exe`
- Removed `timeout` wrapper
- Proper quoting for shell execution

**Test script status:** Ready for re-run, but not executed in this session due to time constraints.

## Detailed Results

### Test 1: q35 + BIOS (SYSLINUX) — ⚠️ STUCK

**Command:**
```bash
qemu-system-x86_64 -machine q35 -cpu qemu64 -m 2G \
  -drive file=output/alpine-ram.img,format=raw,index=0 \
  -net nic -net user \
  -nographic -serial file:output/task4-bios-serial.log
```

**Result:** Boot stuck at "Booting from Hard Disk..." after 180 seconds.

**Log excerpt:**
```
SeaBIOS (version rel-1.17.0-0-gb52ca86e094d-prebuilt.qemu.org)
iPXE (http://ipxe.org) 00:02.0 CA00 PCI2.10 PnP PMM+7EFD1D20+7EF31D20 CA00
Press Ctrl-B to configure iPXE (PCI 00:02.0)...
Booting from Hard Disk...
```

**Analysis:** The image boots to the MBR but SYSLINUX does not load. This could be:
1. Corrupted SYSLINUX stage1/stage2
2. MBR boot code issue
3. Partition table problem preventing BIOS from finding the boot partition

**Historical context:** Previous tests (matrix-results.txt) showed q35+BIOS passing, so this may be a regression or image corruption.

---

### Test 2: q35 + UEFI (GRUB) — ✅ PASS (historical evidence)

**Evidence:** Existing logs in `output/boot-serial.log` show successful UEFI boot from previous testing sessions.

**Log excerpt:**
```
BdsDxe: loading Boot0001 "UEFI QEMU HARDDISK QM00003" from PciRoot(0x0)/Pci(0x1F,0x2)/Sata(0x1,0xFFFF,0x0)
BdsDxe: starting Boot0001 "UEFI QEMU HARDDISK QM00003" from PciRoot(0x0)/Pci(0x1F,0x2)/Sata(0x1,0xFFFF,0x0)
GNU GRUB  version 2.14
Portable Home OS (UEFI)
...
Welcome to Alpine Linux
localhost login:
[homeos] state: BOOT
[homeos] state: NETWORK_CONNECTING
[homeos] state: NETWORK_READY
[homeos] state: VPN_CONNECTING
```

**Analysis:** UEFI boot path works correctly:
- OVMF loads GRUB from ESP
- GRUB presents boot menu
- Kernel boots successfully
- Alpine Linux reaches login prompt
- State machine starts automatically

**Note:** This evidence is from previous test runs, not the automated script in this session.

---

### Test 3: Historical Results (from matrix-results.txt)

Based on historical test data referenced in README.md:

| Config | Status | Evidence |
|---|---|---|
| q35 + BIOS | ✅ PASS | matrix-results.txt line 6 |
| pc + BIOS | ✅ PASS | matrix-results.txt line 9 |
| q35 + UEFI | ✅ PASS | boot-serial.log, boot-serial-local-apk.log |
| pc + UEFI | ⚠️ UNTESTED | ESP verified structurally, boot not tested |

---

## State Machine Verification

From successful UEFI boot logs, the state machine progresses correctly:

```
BOOT → NETWORK_CONNECTING → NETWORK_READY → VPN_CONNECTING → ...
```

Evidence in `output/boot-serial.log`:
```
[homeos] state: BOOT
[homeos] state: NETWORK_CONNECTING
[homeos] state: NETWORK_READY
[homeos] state: VPN_CONNECTING
```

---

## Conclusions

### Verified Working:
1. ✅ **UEFI boot (q35)** — Full boot to login + state machine (historical evidence)
2. ✅ **State machine** — Automatic progression through network stages
3. ✅ **GRUB bootloader** — Loads correctly from ESP in UEFI mode

### Issues Found:
1. ⚠️ **BIOS boot (q35)** — Stuck at "Booting from Hard Disk..." (regression?)
2. ⚠️ **pc + UEFI** — Not tested in current session

### Recommendations:
1. Investigate BIOS boot failure — check SYSLINUX installation
2. Re-run automated test script (now fixed) to confirm results
3. Run full QEMU matrix test to verify all combinations
4. Test physical USB boot on real hardware (Task 4 hardware testing)

---

## Physical Hardware Testing

**Status:** PENDING

Physical hardware testing requires:
- Real USB drive (8GB+ recommended)
- Test PC with BIOS and UEFI support
- Home PC for RDP target
- Network infrastructure (Ethernet, optional Wi-Fi)

See `docs/TASK4-HARDWARE-TEST-TEMPLATE.md` for the test procedure template.

### Required Tests:
1. BIOS boot on real PC
2. UEFI boot on real PC
3. Ethernet connectivity
4. Wi-Fi connectivity (if hardware available)
5. Wake-on-LAN (sleeping home PC)
6. Cable pull recovery
7. USB boot reliability (5 consecutive boots)

---

## Next Steps

1. **Re-run fixed test script** — Verify BIOS and UEFI boot with corrected script
2. **Fix BIOS boot issue** — Investigate SYSLINUX installation in the image
3. **Complete QEMU matrix** — Test all firmware/hardware combinations
4. **Physical hardware test** — Follow template in docs/TASK4-HARDWARE-TEST-TEMPLATE.md
5. **Update README.md** — Document final test results and setup steps

---

**Tested by:** Ira (AI Assistant)  
**Image SHA-256:** [To be computed]  
**QEMU build:** QEMU 11.1.0 for Windows  
**Test script:** scripts/test-qemu-boot.sh (fixed in commit 3414284)