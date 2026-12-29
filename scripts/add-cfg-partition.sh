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
echo "=== Partition table BEFORE ==="
sgdisk -p "$WORK"

echo
echo "=== Step 2: Move backup GPT to new end, add HOMEOS_CFG partition ==="
# Move backup GPT header to the new end of the enlarged image
sgdisk -e "$WORK"
echo "Backup GPT relocated."

# Add a 64 MB partition at the end (type code EF00 would be wrong; use a Linux data type)
# sgdisk partition numbers: 0 = start, default end
# -n 4 : new partition number 4
# -n 4 0 0 : start at last free sector, end at last usable sector (auto)
sgdisk -n 4:0:0 -c 4:HOMEOS_CFG -t 4:0700 "$WORK"
echo "Partition 4 added."

echo
echo "=== Partition table AFTER ==="
sgdisk -p "$WORK"

echo
echo "=== Verify old partitions unchanged ==="
echo "Comparing partitions 1-3 between original and modified:"
diff <(sgdisk -p "$IMG" | grep -E '^\s+[1-3]\s') \
     <(sgdisk -p "$WORK" | grep -E '^\s+[1-3]\s') \
     && echo "PASS: Partitions 1-3 are identical." \
     || echo "FAIL: Partitions 1-3 differ!"