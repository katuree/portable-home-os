# Finding: two-writer MBR collision (2026-09-21)

Evidence preserved from the session where esp_guard caught its first real bug.

## Symptom
- p1 on disk: ESP tree `/EFI/BOOTX64.EFI` + `/EFI/GRUB/GRUB.CFG`, BPB spfat=3151.
- MBR p1 type byte: 0x0C (Win95 FAT32 LBA) — NOT 0xEF.
- esp-fixer.py's own code writes 0xEF ("OVMF boot mgr requires 0xEF") — yet the
  on-disk byte was 0x0C, and spfat 3151 does not match esp-fixer's geometry
  constants. Conclusion: the MBR and the BPB came from two different writers;
  a third tool overwrote the MBR after esp-fixer ran.
- Strong candidate root cause for OVMF never registering a Boot#### entry
  (pc+UEFI falling to EFI Shell): firmware will not register an ESP that is
  not type 0xEF.

## Class
Third occurrence of "two writers touched the same disk image" (after the media-
byte mismatch and the cluster-2 boot-sector-overwrite `eb5890...` collision).

## Process fixes landed with this note
1. `scripts/esp_guard.py` — SHA256 sidecar of p1 (`<disk>.p1-sha256`), written
   by mk_esp.py after injection; `require()` refuses boots of a stale p1
   (wired into boot-probe.py; check-cfg-paths.py calls it too).
2. All p1 writers except mk_esp.py retired to `scripts/archive/*.py.deprecated`
   (esp-fixer, esp-build, esp-fsinfo-fix, mk-donor-esp, mk-esp2). mk_esp.py is
   the single canonical writer (pyfatfs cross-check, dual CFG placement,
   sidecar). Muscle-memory invocation (`python scripts/esp-fixer.py`) is broken;
   git history keeps the code for diffing.
3. Layout ruling: mk_esp.py's standard layout (/EFI/BOOT/BOOTX64.EFI + GRUB.CFG
   at both prefix /BOOT/GRUB and <dir-of-efi>/grub) is the ONLY layout to
   reason about. The irregular /EFI/BOOTX64.EFI seen in older images was an
   accident of esp-fixer, never a supported design — do not document it as
   viable.

## Verification chain for the next boot attempt (step 0)
mk_esp.py (canonical) -> verify-esp.py (expect `p1: type=0xef` and
/EFI/BOOT/BOOTX64.EFI tree) -> check-cfg-paths.py (placement + CFG identity) ->
boot-probe.py q35 control -> pc matrix.
