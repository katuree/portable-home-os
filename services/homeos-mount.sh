#!/bin/sh
# homeos-mount — mount HOMEOS_CFG partition and expose it as /mnt/cfg
#
# All settings, keys, and Wi-Fi profiles are read directly from HOMEOS_CFG.
# Nothing is copied to /etc/homeos — the config partition is the single source of truth.
#
# USB layout (4 partitions):
#   p1: ESP (160M FAT32) — GRUB boot files only
#   p2: Swap (400M)
#   p3: Root (2.5G ext4) — HomeOS image
#   p4: HOMEOS_CFG (64M FAT32, labelled) — all settings, keys, Wi-Fi profiles
#
# Config partition is discovered by label HOMEOS_CFG.
# Called early in boot (before homeos-init).

set -u

MNT=/mnt/cfg
mkdir -p "$MNT"
CFG_DEV=""

# Try to find config partition by label HOMEOS_CFG
if command -v blkid >/dev/null 2>&1; then
    for dev in /dev/disk/by-label/HOMEOS_CFG /dev/sdb4 /dev/sdc4 /dev/sdd4 /dev/vdb4 /dev/vdc4 /dev/mmcblk0p4; do
        if [ -b "$dev" ]; then
            label=$(blkid -o value -s LABEL "$dev" 2>/dev/null || true)
            if [ "$label" = "HOMEOS_CFG" ]; then
                mount -o rw,sync "$dev" "$MNT" 2>/dev/null
                if [ -f "$MNT/homeos.conf" ] || [ -f "$MNT/HOMEOS.CNF" ]; then
                    CFG_DEV="$dev"
                    echo "[homeos-mount] config found on $CFG_DEV (label HOMEOS_CFG)"
                    break
                fi
                umount "$MNT" 2>/dev/null
            fi
        fi
    done
fi

# If no config partition found, show "not configured" message and exit
if [ -z "$CFG_DEV" ]; then
    echo ""
    echo "================================================"
    echo "  HOME OS — NOT CONFIGURED"
    echo "================================================"
    echo ""
    echo "No HOMEOS_CFG partition found."
    echo ""
    echo "To configure this system:"
    echo "  1. Create a FAT32 partition with label HOMEOS_CFG"
    echo "  2. Copy homeos.conf to that partition"
    echo "  3. Add tailscale.key, rdp.creds, truenas_key as needed"
    echo "  4. Reboot"
    echo ""
    echo "================================================"
    exit 1
fi

# Export mount point for other scripts
echo "$MNT" > /run/homeos-cfg-mount

# Persistent diagnostics
LOGMNT="$MNT/homeos-logs"
mkdir -p "$LOGMNT" 2>/dev/null || true
printf '%s\n' "$CFG_DEV" > /run/homeos-cfg-device
{
    date '+%Y-%m-%dT%H:%M:%S%z'
    echo "mounted_device=$CFG_DEV"
    echo "mountpoint=$MNT"
} >> "$LOGMNT/mount.log" 2>/dev/null || true
sync
echo "[homeos-mount] config loaded from $CFG_DEV"
