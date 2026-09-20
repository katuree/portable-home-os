#!/bin/bash
# image-hybrid-repack.sh — add a vfat ESP to output/alpine-ram.img HOST-SIDE (no VM).
# Layout target (MBR): p1 = FAT32 ESP @2048.. (200M, type 0c, bootable), p2 = existing ext4 root (kept untouched!).
# We KEEP the old root partition bytes in place? No — new layout moves root.
# Safer minimal change: shrink-free approach = rebuild partition table where p2 start == OLD p2 start,
# and carve p1 from the unpartitioned gap BEFORE the old p1 (sectors 2048..616447 held old ext4 /boot).
# Steps: back up old p1 (boot) contents, write new table (p1 vfat ESP at 2048 size 409600 = to sector 411647;
# p2 = old root unchanged), mkfs.vfat p1 into image, mount via loop, drop EFI/BOOT/BOOTX64.EFI + grub.cfg,
# re-create old /boot ext4 contents INSIDE root at /boot? GRUB-BIOS chain: keep syslinux in old p1... 
# -> Too invasive to do blind. THIS SCRIPT DOES ONLY: backup image, create ESP filesystem in the GAP,
# and writes grub EFI + grub.cfg there. Old p1 (syslinux /boot) is NOT touched. BIOS chain unchanged.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd -W)"
IMG="$ROOT/output/alpine-ram.img"
ESP="$ROOT/output/esp-staging"
NEW="$ROOT/output/alpine-ram-hybrid.img"
[ -f "$IMG" ] || { echo "no image"; exit 1; }
cp -f "$IMG" "$NEW"
echo "backed up -> $NEW"

# Old layout: p1 ext4 boot 2048+614400 (ends 616447), p2 root 616448+... 
# New ESP goes into sectors 2048..616447 ONLY IF old p1 is no longer referenced by fstab/grub.
# We must NOT break BIOS boot, so instead: ESP = new region AFTER root? disk is only 1600M, likely no gap.
# -> Print layout so decision is evidence-based, then stop for the layout-based branch.
python - "$NEW" <<'EOF'
import sys, struct
data=open(sys.argv[1],"rb").read(512*6)
for i in range(4):
    e=data[446+16*i:462+16*i]
    st,sz=struct.unpack("<II", e[8:16])
    print(f"part{i+1}: type=0x{e[4]:02x} start={st} size={sz} end={st+sz-1}")
print("disk bytes:", len(open(sys.argv[1],"rb").seek(0,2)))
EOF
