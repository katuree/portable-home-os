#!/bin/sh
# homeos-mount — mount the USB config partition at /mnt/usb (ro), copy config in.
# USB layout (single partition FAT/ext4): homeos.conf, tailscale.key, rdp.creds, wifi profiles.
# Called early in boot (before homeos-init) and on hotplug via mdev/udev hook.
USBDEV=${1:-/dev/sdb1}
MNT=/mnt/usb
mkdir -p "$MNT"
# try common device names if default missing
for d in /dev/sdb1 /dev/sdc1 /dev/vdb1 /dev/mmcblk0p1; do
  [ -b "$d" ] && { USBDEV=$d; break; }
done
if [ ! -b "$USBDEV" ]; then
  echo "[homeos-mount] no USB config device found" >&2
  exit 1
fi
# FAT first (most USB sticks), else ext4
mount -o ro "$USBDEV" "$MNT" 2>/dev/null || mount -t vfat -o ro "$USBDEV" "$MNT" 2>/dev/null || { echo "[homeos-mount] mount failed" >&2; exit 1; }
# copy config into /etc/homeos (writable, RAM)
mkdir -p /etc/homeos
cp -a "$MNT"/homeos.conf /etc/homeos/ 2>/dev/null
cp -a "$MNT"/tailscale.key /etc/homeos/ 2>/dev/null
cp -a "$MNT"/rdp.creds /etc/homeos/ 2>/dev/null
# wifi secrets
if [ -d "$MNT/system-connections" ]; then
  mkdir -p /etc/NetworkManager/system-connections
  cp -a "$MNT/system-connections/." /etc/NetworkManager/system-connections/ 2>/dev/null
  chmod 600 /etc/NetworkManager/system-connections/* 2>/dev/null
fi
chmod 600 /etc/homeos/*.key /etc/homeos/*.creds 2>/dev/null
echo "[homeos-mount] config loaded from $USBDEV"
