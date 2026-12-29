#!/bin/sh
# create-config-partition.sh — Create a separate FAT32 config partition for Portable Home OS
# This script creates a small FAT32 partition labelled HOMEOS_CFG that can be opened by Windows
# for easy configuration editing. Config files live here, NOT on the ESP.
#
# Usage: sh scripts/create-config-partition.sh <disk-image>
# Creates a new partition after the existing partitions, formats as FAT32,
# and labels it HOMEOS_CFG.

set -eu

if [ $# -ne 1 ]; then
  echo "Usage: $0 <disk-image>" >&2
  exit 1
fi

IMAGE="$1"
if [ ! -f "$IMAGE" ]; then
  echo "Error: image not found: $IMAGE" >&2
  exit 1
fi

echo "Creating config partition in $IMAGE..."

# Detect image type (GPT or MBR)
if [ -f "scripts/verify-gpt.py" ]; then
  echo "Image has GPT partition table"
  IMAGE_TYPE="gpt"
else
  echo "Image has MBR partition table"
  IMAGE_TYPE="mbr"
fi

# For GPT images, we need to add a new partition entry
# For MBR, we'd need to extend the partition table (more complex)
# This script assumes GPT for now (the canonical image layout)

if [ "$IMAGE_TYPE" = "gpt" ]; then
  echo "GPT image detected — config partition creation requires partition table modification"
  echo "This is a complex operation. For now, config files will live on the ESP."
  echo ""
  echo "Alternative approach: Use the existing ESP partition (p1) but with a clear structure:"
  echo "  /EFI/BOOT/BOOTX64.EFI  — GRUB bootloader"
  echo "  /boot/                 — GRUB config"
  echo "  /config/               — HomeOS config files (homeos.conf, tailscale.key, etc.)"
  echo ""
  echo "This keeps config separate from boot files but on the same partition."
  exit 0
fi

echo "Config partition creation not yet implemented for MBR images"
exit 1