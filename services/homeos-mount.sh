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
# Config partition is discovered by label HOMEOS_CFG using findfs.
# Called early in boot (before homeos-init).

set -u

MNT=/mnt/cfg
LOGDIR=/var/log/homeos
LOGFILE="$LOGDIR/mount.log"

mkdir -p "$MNT" "$LOGDIR" 2>/dev/null || true

log() {
    printf '%s %s\n' "$(date '+%Y-%m-%dT%H:%M:%S%z')" "$*" >> "$LOGFILE" 2>/dev/null || true
}

log "homeos-mount starting"
log "mountpoint=$MNT"

# Ensure vfat module is loaded (for FAT32 config partition)
if ! lsmod 2>/dev/null | grep -q '^vfat '; then
    log "loading vfat module"
    modprobe vfat 2>>"$LOGFILE" || log "modprobe vfat failed: $?"
fi

# Try to find config partition by label HOMEOS_CFG using findfs
# Retry for up to 30 seconds, as USB devices can be slow to initialize
CFG_DEV=""
retry_count=0
max_retries=30

while [ $retry_count -lt $max_retries ]; do
    # Use findfs to discover partition by label (more reliable than hardcoded names)
    CFG_DEV=$(findfs LABEL=HOMEOS_CFG 2>/dev/null || true)
    
    if [ -n "$CFG_DEV" ] && [ -b "$CFG_DEV" ]; then
        log "found config partition: $CFG_DEV"
        
        # Try to mount with explicit vfat filesystem type
        mount_output=$(mount -t vfat -o rw,sync "$CFG_DEV" "$MNT" 2>&1)
        mount_rc=$?
        
        if [ $mount_rc -eq 0 ]; then
            log "mount succeeded"
            
            # Check if homeos.conf exists (case-insensitive for FAT32)
            if [ -f "$MNT/homeos.conf" ] || [ -f "$MNT/HOMEOS.CNF" ]; then
                log "config file found: $MNT/homeos.conf"
                echo "[homeos-mount] config found on $CFG_DEV (label HOMEOS_CFG)"
                break
            else
                log "config file not found in $MNT (expected homeos.conf)"
                umount "$MNT" 2>/dev/null || true
            fi
        else
            log "mount failed: $mount_output (rc=$mount_rc)"
        fi
        
        # If we got here, mount failed or config not found - try again
        CFG_DEV=""
    else
        log "findfs returned nothing (attempt $((retry_count + 1))/$max_retries)"
    fi
    
    retry_count=$((retry_count + 1))
    sleep 1
done

# If no config partition found after retries, show "not configured" message and exit
if [ -z "$CFG_DEV" ]; then
    log "FAILED: no HOMEOS_CFG partition found after $max_retries attempts"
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
printf '%s\n' "$CFG_DEV" > /run/homeos-cfg-device

log "SUCCESS: config loaded from $CFG_DEV"
sync
echo "[homeos-mount] config loaded from $CFG_DEV"