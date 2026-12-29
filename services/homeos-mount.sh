#!/bin/sh
# homeos-mount — mount the USB config partition read/write, copy config into /etc/homeos,
# and expose a persistent diagnostic directory on the USB.
#
# USB layout (3 partitions):
#   p1: ESP (160M FAT32) — GRUB boot files only
#   p2: HOMEOS_CFG (small FAT32, labelled) — config files, Windows-accessible
#   p3: ext4 root (1.5G) — HomeOS image
#
# Config partition is discovered by label HOMEOS_CFG (preferred) or by
# checking for config files on any FAT32 partition (fallback).
# Called early in boot (before homeos-init) and on hotplug.

set -u

MNT=/mnt/usb
mkdir -p "$MNT"
USBDEV=""
CFG_MNT=""

# Function to safely parse KEY=value config without executing as shell
parse_config() {
  local file="$1"
  [ -r "$file" ] || return 1
  
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
      ''|\#*) continue ;;
      *=*) ;;
      *) continue ;;
    esac
    
    local key="${line%%=*}"
    local value="${line#*=}"
    
    # Validate key
    case "$key" in
      [A-Za-z_]*[A-Za-z0-9_]*) ;;
      *) continue ;;
    esac
    
    # Trim whitespace
    key=$(echo "$key" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
    value=$(echo "$value" | sed 's/^[[:space:]]*//')
    
    # Remove surrounding quotes
    case "$value" in
      \"*\") value="${value#\"}"; value="${value%\"}" ;;
      \'*\') value="${value#\'}"; value="${value%\'}" ;;
    esac
    
    # Export safely
    export "$key=$(printf '%q' "$value")"
  done < "$file"
}

# Try to find config partition by label HOMEOS_CFG
if command -v blkid >/dev/null 2>&1; then
  for dev in /dev/disk/by-label/HOMEOS_CFG /dev/sdb1 /dev/sdc1 /dev/sdd1 /dev/vdb1 /dev/vdc1 /dev/mmcblk0p2; do
    if [ -b "$dev" ]; then
      label=$(blkid -o value -s LABEL "$dev" 2>/dev/null || true)
      if [ "$label" = "HOMEOS_CFG" ]; then
        mount -o rw,sync "$dev" "$MNT" 2>/dev/null
        if [ -f "$MNT/homeos.conf" ] || [ -f "$MNT/HOMEOS.CNF" ]; then
          USBDEV="$dev"
          CFG_MNT="$MNT"
          echo "[homeos-mount] config found on $USBDEV (label HOMEOS_CFG)"
          break
        fi
        umount "$MNT" 2>/dev/null
      fi
    fi
  done
fi

# Fallback: check if ESP is already mounted at /boot/efi and has config
if [ -z "$USBDEV" ]; then
  if mountpoint -q /boot/efi 2>/dev/null && { [ -f /boot/efi/homeos.conf ] || [ -f /boot/efi/HOMEOS.CNF ]; }; then
    mount -o remount,rw /boot/efi 2>/dev/null || true
    CFG_MNT=/boot/efi
    USBDEV=$(awk '$2 == "/boot/efi" {print $1; exit}' /proc/mounts)
    echo "[homeos-mount] using ESP as config partition (legacy)"
  fi
fi

# Fallback: scan FAT32 partitions for config files
if [ -z "$USBDEV" ]; then
  for d in /dev/sda1 /dev/sdb1 /dev/sdc1 /dev/sdd1 /dev/vda1 /dev/vdb1 /dev/mmcblk0p1; do
    if [ -b "$d" ]; then
      if blkid -o value -s TYPE "$d" 2>/dev/null | grep -qi "vfat\|fat32"; then
        mount -o rw,sync "$d" "$MNT" 2>/dev/null
        if [ -f "$MNT/homeos.conf" ] || [ -f "$MNT/HOMEOS.CNF" ]; then
          USBDEV="$d"
          CFG_MNT="$MNT"
          echo "[homeos-mount] config found on $USBDEV (no label)"
          break
        fi
        umount "$MNT" 2>/dev/null
      fi
    fi
  done
fi

# If no config partition found, exit with error
if [ -z "$USBDEV" ]; then
  echo "[homeos-mount] no config partition found" >&2
  exit 1
fi

# Copy config files to /etc/homeos using safe parsing
mkdir -p /etc/homeos

# Parse homeos.conf safely
if [ -f "$CFG_MNT/homeos.conf" ]; then
  parse_config "$CFG_MNT/homeos.conf"
  cp -a "$CFG_MNT/homeos.conf" /etc/homeos/homeos.conf
fi

# Copy other config files (these are not shell scripts, just data)
for pair in "tailscale.key:tailscale.key" "TAILSCA.KEY:tailscale.key" \
            "rdp.creds:rdp.creds" "RDP.CRE:rdp.creds" \
            "truenas_key:truenas_key" "TRUENAS.KEY:truenas_key"; do
  src=${pair%%:*}; dst=${pair#*:}
  if [ -f "$CFG_MNT/$src" ]; then
    cp -a "$CFG_MNT/$src" "/etc/homeos/$dst"
  fi
done

# Copy network connections if present
if [ -d "$CFG_MNT/system-connections" ]; then
  mkdir -p /etc/NetworkManager/system-connections
  cp -a "$CFG_MNT/system-connections/." /etc/NetworkManager/system-connections/ 2>/dev/null
  chmod 600 /etc/NetworkManager/system-connections/* 2>/dev/null
fi

# Secure the secrets
chmod 600 /etc/homeos/tailscale.key /etc/homeos/rdp.creds /etc/homeos/truenas_key 2>/dev/null

# Persistent diagnostics survive a black screen and reboot. Never copy secrets here.
LOGMNT="$CFG_MNT/homeos-logs"
mkdir -p "$LOGMNT"
printf '%s\n' "$USBDEV" > /run/homeos-usb-device
printf '%s\n' "$LOGMNT" > /run/homeos-usb-log-dir
{
  date '+%Y-%m-%dT%H:%M:%S%z'
  echo "mounted_device=$USBDEV"
  echo "mountpoint=$CFG_MNT"
} >> "$LOGMNT/mount.log" 2>/dev/null || true
sync
echo "[homeos-mount] config loaded from $USBDEV"
