#!/bin/sh
# homeos-mount — mount the USB config partition at /mnt/usb (ro), copy config into /etc/homeos.
# USB layout (FAT stick): homeos.conf, tailscale.key, rdp.creds, truenas_key, system-connections/.
# Called early in boot (before homeos-init) and on hotplug.
MNT=/mnt/usb
mkdir -p "$MNT"
USBDEV=""
for d in /dev/sdb1 /dev/sdc1 /dev/sda1 /dev/vdb1 /dev/mmcblk0p1; do
  [ -b "$d" ] && { USBDEV=$d; break; }
done
[ -z "$USBDEV" ] && { echo "[homeos-mount] no USB config device found" >&2; exit 1; }
mount -o ro "$USBDEV" "$MNT" 2>/dev/null || mount -t vfat -o ro "$USBDEV" "$MNT" 2>/dev/null || { echo "[homeos-mount] mount failed" >&2; exit 1; }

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
