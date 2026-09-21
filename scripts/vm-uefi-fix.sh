#!/bin/bash
# vm-uefi-fix.sh — Phase 9 ESP fix, offline (no QEMU needed):
#   1. verify current layout of output/alpine-ram.img (expect p1 FAT32 HOMEOS_ESP, p2 ext4 root)
#   2. repack: new image = p1 FAT32 ESP (grub-install --removable payload) + p2 = old p2 bytes copied verbatim
#   3. verify EFI/BOOT/BOOTX64.EFI exists on the ESP region BEFORE any QEMU run
# Host-side only (7-Zip + python), no Linux loop-mount needed.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd -W)"
IMG="$ROOT/output/alpine-ram.img"
ESPDIR="$ROOT/output/esp-payload"
STAGE="$ROOT/output/esp.img"
OUT="$ROOT/output/alpine-ram-uefi.img"
SZ1=209715200   # p1 bytes (409600 sectors)
OFF2=210763776  # p2 byte offset (411648*512)
rm -rf "$ESPDIR"; mkdir -p "$ESPDIR/EFI/BOOT" "$ESPDIR/grub" "$ESPDIR/boot"

echo "== stage 1: layout check =="
python - "$IMG" <<'EOF'
import sys, struct
d=open(sys.argv[1],"rb").read(512*6)
for i in range(4):
    e=d[446+16*i:462+16*i]
    st,s=struct.unpack("<II", e[8:16])
    print(f"part{i+1}: type=0x{e[4]:02x} start={st} size={s}")
EOF

echo "== stage 2: build ESP payload tree (needs grub-mkimage or 7-Zip-mounted grub-install) =="
echo "payload dir: $ESPDIR"
echo "see scripts/esp-grub-install.sh for how the EFI/BOOT/BOOTX64.EFI gets produced"
