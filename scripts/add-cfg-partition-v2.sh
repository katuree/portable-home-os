#!/bin/bash
set -euo pipefail

REPO="/mnt/g/Obsidian_Vaults/Mugen/Projects/portable-home-os"
IMG="$REPO/output/alpine-ram.img"
WORK="$REPO/output/alpine-ram-with-cfg.img"

echo "=== Step 1: Copy image and enlarge by 128 MB ==="
cp "$IMG" "$WORK"
ORIG_SIZE=$(stat -c%s "$WORK")
NEW_SIZE=$((ORIG_SIZE + 128 * 1024 * 1024))
echo "Original size: $ORIG_SIZE bytes"
echo "New size:      $NEW_SIZE bytes (added 128 MB)"
truncate -s "$NEW_SIZE" "$WORK"
ls -lh "$WORK"

echo
echo "=== Step 2: Repair GPT CRCs and relocate backup ==="
# First, try to fix the GPT CRC issues
echo "Attempting GPT repair..."
sgdisk -e "$WORK" || echo "sgdisk -e failed, trying alternative..."

echo
echo "=== Partition table BEFORE ==="
sgdisk -p "$WORK" || {
    echo "sgdisk -p failed. Trying to print partition info with parted..."
    parted "$WORK" print || echo "parted also failed"
}

echo
echo "=== Step 3: Add HOMEOS_CFG partition ==="
# Add a 64 MB partition at the end
# -n 4:0:0 = partition 4, start at first free sector, end at last usable sector
# -c 4:HOMEOS_CFG = set partition name
# -t 4:0700 = set type to Microsoft Basic Data (FAT32 compatible)
sgdisk -n 4:0:0 -c 4:HOMEOS_CFG -t 4:0700 "$WORK"

echo
echo "=== Partition table AFTER ==="
sgdisk -p "$WORK"

echo
echo "=== Verify old partitions unchanged ==="
echo "Comparing partitions 1-3 between original and modified:"
if diff <(sgdisk -p "$IMG" 2>/dev/null | grep -E '^\s+[1-3]\s' || echo "original parse failed") \
     <(sgdisk -p "$WORK" 2>/dev/null | grep -E '^\s+[1-3]\s' || echo "modified parse failed"); then
    echo "PASS: Partitions 1-3 are identical."
else
    echo "FAIL: Partitions 1-3 differ or parsing failed!"
fi