#!/bin/sh
# homeos-mount — mount the USB config partition at /mnt/usb (ro), copy config into /etc/homeos.
# USB layout (2-partition stick):
#   p1: ESP (160M FAT32) — GRUB boot files + config files (homeos.conf, tailscale.key, rdp.creds, truenas_key)
#   p2: ext4 root (1.5G) — HomeOS image
# Config partition is the ESP (p1), mounted first; files live at its root alongside GRUB.
# Called early in boot (before homeos-init) and on hotplug.
MNT=/mnt/usb
mkdir -p "$MNT"
USBDEV=""
# Prefer p1 of the boot disk (ESP) since config files live alongside GRUB
# Check /dev/sda1 first (most common for single-disk boot), then /dev/vda1, then others
for d in /dev/sda1 /dev/vda1 /dev/sdb1 /dev/sdc1 /dev/vdb1 /dev/mmcblk0p1; do
  if [ -b "$d" ]; then
    # Verify it's FAT32 before mounting
    if blkid -o value -s TYPE "$d" 2>/dev/null | grep -qi "vfat\|fat32"; then
      # Verify it has config files (distinguishes ESP from other FAT partitions)
      mount -o ro "$d" "$MNT" 2>/dev/null
      if [ -f "$MNT/homeos.conf" ]; then
        USBDEV="$d"
        echo "[homeos-mount] config found on $USBDEV"
        break
      fi
      umount "$MNT" 2>/dev/null
    fi
  fi
done

# If no config partition found, exit with error
if [ -z "$USBDEV" ]; then
  echo "[homeos-mount] no config partition found" >&2
  exit 1
fi

mkdir -p /etc/homeos
for f in homeos.conf tailscale.key rdp.creds truenas_key; do
  [ -f "$MNT/$f" ] && cp -a "$MNT/$f" /etc/homeos/
done
if [ -d "$MNT/system-connections" ]; then
  mkdir -p /etc/NetworkManager/system-connections
  cp -a "$MNT/system-connections/." /etc/NetworkManager/system-connections/ 2>/dev/null
  chmod 600 /etc/NetworkManager/system-connections/* 2>/dev/null
fi
chmod 600 /etc/homeos/tailscale.key /etc/homeos/rdp.creds /etc/homeos/truenas_key 2>/dev/null
echo "[homeos-mount] config loaded from $USBDEV"
