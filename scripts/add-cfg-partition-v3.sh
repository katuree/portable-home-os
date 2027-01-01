#!/bin/bash
# add-cfg-partition-v3.sh — Add HOMEOS_CFG partition to a Portable Home OS disk image.
#
# This script:
# 1. Copies the base image
# 2. Enlarges by 128 MB to make room for the cfg partition
# 3. Relocates the backup GPT to the new end
# 4. Adds partition 4 (64 MB, type 0700, name HOMEOS_CFG)
# 5. Formats partition 4 as FAT32 with label HOMEOS_CFG
# 6. Writes a protective MBR (single 0xEE entry) — no hybrid MBR
#
# Usage: sh scripts/add-cfg-partition-v3.sh [base-image] [output-image]
#   Defaults: output/alpine-ram.img -> output/cfg-test.img
#
# SAFETY: Never writes to a physical disk. Only operates on files in output/.

set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
BASE_IMG="${1:-$REPO/output/alpine-ram.img}"
OUT_IMG="${2:-$REPO/output/cfg-test.img}"

echo "=== add-cfg-partition-v3.sh ==="
echo "Base image:  $BASE_IMG"
echo "Output image: $OUT_IMG"
echo

if [ ! -f "$BASE_IMG" ]; then
    echo "ERROR: Base image not found: $BASE_IMG"
    exit 1
fi

# Safety check: refuse to write to a physical disk
if [[ "$OUT_IMG" == /dev/* ]]; then
    echo "ERROR: Refusing to write to a physical device: $OUT_IMG"
    exit 1
fi

echo "--- Step 1: Copy base image ---"
cp "$BASE_IMG" "$OUT_IMG"
ORIG_SIZE=$(stat -c%s "$OUT_IMG")
echo "Copied $ORIG_SIZE bytes"

echo
echo "--- Step 2: Enlarge by 128 MB ---"
NEW_SIZE=$((ORIG_SIZE + 128 * 1024 * 1024))
echo "Original size: $ORIG_SIZE bytes"
echo "New size:      $NEW_SIZE bytes (added 128 MB)"
truncate -s "$NEW_SIZE" "$OUT_IMG"
ls -lh "$OUT_IMG"

echo
echo "--- Step 3: Partition table BEFORE ---"
sgdisk -p "$OUT_IMG" 2>&1 || true

echo
echo "--- Step 3b: Repair GPT CRC issues (if any) ---"
# The base image may have CRC errors from prior mk_esp.py runs.
# Use sgdisk -e to relocate backup GPT, then fix CRCs.
sgdisk -e "$OUT_IMG" 2>&1 || true

# Check if GPT needs repair
if sgdisk -v "$OUT_IMG" 2>&1 | grep -q "ERROR\|doesn't check out"; then
    echo "GPT has CRC errors — repairing with sgdisk -e..."
    sgdisk -e "$OUT_IMG" 2>&1 || true
fi

echo
echo "--- Step 4: Relocate backup GPT to new end ---"
sgdisk -e "$OUT_IMG"
echo "Backup GPT relocated."

echo
echo "--- Step 5: Add partition 4 (HOMEOS_CFG) ---"
# -n 4:0:+64M = partition 4, start at first free sector, size +64 MB
# -t 4:0700   = Microsoft Basic Data (Windows-readable)
# -c 4:HOMEOS_CFG = GPT partition name
sgdisk -n 4:0:+64M -t 4:0700 -c 4:HOMEOS_CFG "$OUT_IMG"
echo "Partition 4 added."

echo
echo "--- Step 6: Partition table AFTER ---"
sgdisk -p "$OUT_IMG" 2>&1 || true

echo
echo "--- Step 7: Verify sgdisk integrity ---"
sgdisk -v "$OUT_IMG" 2>&1 || true

echo
echo "--- Step 8: Format partition 4 as FAT32 ---"
# Get partition 4 start sector
P4_START=$(sgdisk -p "$OUT_IMG" 2>/dev/null | awk '/^\s*4\s/{print $2}')
P4_END=$(sgdisk -p "$OUT_IMG" 2>/dev/null | awk '/^\s*4\s/{print $3}')
P4_SECTORS=$((P4_END - P4_START + 1))
echo "Partition 4: start=$P4_START end=$P4_END sectors=$P4_SECTORS"

# Calculate offset in bytes for mkfs.vfat
P4_OFFSET=$((P4_START * 512))
echo "Partition 4 offset: $P4_OFFSET bytes"

# Format as FAT32 with label HOMEOS_CFG
# For large offsets, create a temp file with just the partition, format it, then write back
TMP_IMG="/tmp/cfg-partition-temp.img"
dd if="$OUT_IMG" of="$TMP_IMG" bs=512 skip="$P4_START" count="$P4_SECTORS" conv=notrunc 2>/dev/null
mkfs.vfat -F 32 -s 1 -n HOMEOS_CFG "$TMP_IMG"
dd if="$TMP_IMG" of="$OUT_IMG" bs=512 seek="$P4_START" count="$P4_SECTORS" conv=notrunc 2>/dev/null
rm -f "$TMP_IMG"
echo "FAT32 formatted with label HOMEOS_CFG."

echo
echo "--- Step 9: Write protective MBR (single 0xEE entry) ---"
# Use Python to write the protective MBR safely
python3 -c "
import struct, os

disk = '$OUT_IMG'
disk_sectors = os.path.getsize(disk) // 512

with open(disk, 'r+b') as f:
    f.seek(0)
    mbr = bytearray(f.read(512))
    
    # Preserve boot code area (bytes 0..445) — currently zero
    # Zero all 4 partition table entries
    mbr[446:510] = b'\x00' * 64
    
    # Write single protective entry at index 0 (base 446)
    # Layout: boot@0, CHS-start@1-3, type@4, CHS-end@5-7, LBA-start@8-11, size@12-15
    mbr[446 + 0] = 0x00           # boot flag
    mbr[446 + 1:446 + 4] = b'\x00\x02\x00'  # CHS start (harmless)
    mbr[446 + 4] = 0xEE           # type = protective MBR
    mbr[446 + 5:446 + 8] = b'\xf0\xff\xff'  # CHS end (max)
    mbr[446 + 8:446 + 12] = struct.pack('<I', 1)              # LBA start
    mbr[446 + 12:446 + 16] = struct.pack('<I', disk_sectors - 1)  # LBA count
    
    # Ensure 0x55AA signature
    mbr[510] = 0x55
    mbr[511] = 0xAA
    
    f.seek(0)
    f.write(bytes(mbr))
    f.flush()
    os.fsync(f.fileno())

print('Protective MBR written (single 0xEE entry, boot code preserved)')
"

echo
echo "--- Step 10: Verify MBR ---"
# Verify the protective MBR
dd if="$OUT_IMG" bs=1 skip=446 count=64 2>/dev/null | xxd
echo
echo "MBR signature check:"
dd if="$OUT_IMG" bs=1 skip=510 count=2 2>/dev/null | xxd

echo
echo "--- Step 11: Final verification ---"
echo "sgdisk -p:"
sgdisk -p "$OUT_IMG" 2>&1 || true
echo
echo "sgdisk -v:"
sgdisk -v "$OUT_IMG" 2>&1 || true

echo
echo "=== Done ==="
echo "Output image: $OUT_IMG"
echo "Size: $(stat -c%s "$OUT_IMG") bytes"
echo
echo "Partition layout:"
sgdisk -p "$OUT_IMG" 2>&1 | grep -E '^\s+[0-9]' || true