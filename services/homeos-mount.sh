#!/bin/sh
# homeos-mount — mount the USB config partition read/write, copy config into /etc/homeos,
# and expose a persistent diagnostic directory on the USB.
# USB layout (2-partition stick):
#   p1: ESP (160M FAT32) — GRUB boot files + config files (homeos.conf, tailscale.key, rdp.creds, truenas_key)
#   p2: ext4 root (1.5G) — HomeOS image
# Config partition is the ESP (p1), mounted first; files live at its root alongside GRUB.
# Called early in boot (before homeos-init) and on hotplug.
MNT=/mnt/usb
mkdir -p "$MNT"
USBDEV=""
# If the boot scripts already mounted the ESP at /boot/efi, reuse that mount.
# Remount it read/write so diagnostics survive a black-screen reboot.
if mountpoint -q /boot/efi 2>/dev/null && { [ -f /boot/efi/homeos.conf ] || [ -f /boot/efi/HOMEOS.CNF ]; }; then
  mount -o remount,rw /boot/efi 2>/dev/null || true
  MNT=/boot/efi
  USBDEV=$(awk '$2 == "/boot/efi" {print $1; exit}' /proc/mounts)
fi
# Prefer p1 of the boot disk (ESP) since config files live alongside GRUB
# Check /dev/sda1 first (most common for single-disk boot), then /dev/vda1, then others
if [ -z "$USBDEV" ]; then
for d in /dev/sda1 /dev/vda1 /dev/sdb1 /dev/sdc1 /dev/vdb1 /dev/mmcblk0p1; do
  if [ -b "$d" ]; then
    # Verify it's FAT32 before mounting
    if blkid -o value -s TYPE "$d" 2>/dev/null | grep -qi "vfat\|fat32"; then
      # Verify it has config files (distinguishes ESP from other FAT partitions).
      # The image writer uses strict 8.3 aliases; Windows/Rufus-created media may
      # instead expose the long names.
      mount -o rw,sync "$d" "$MNT" 2>/dev/null
      if [ -f "$MNT/homeos.conf" ] || [ -f "$MNT/HOMEOS.CNF" ]; then
        USBDEV="$d"
        echo "[homeos-mount] config found on $USBDEV"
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

mkdir -p /etc/homeos
for pair in "homeos.conf:homeos.conf" "HOMEOS.CNF:homeos.conf" "tailscale.key:tailscale.key" "TAILSCA.KEY:tailscale.key" "rdp.creds:rdp.creds" "RDP.CRE:rdp.creds" "truenas_key:truenas_key" "TRUENAS.KEY:truenas_key"; do
  src=${pair%%:*}; dst=${pair#*:}
  if [ -f "$MNT/$src" ]; then
    cp -a "$MNT/$src" "/etc/homeos/$dst"
  fi
done
if [ -d "$MNT/system-connections" ]; then
  mkdir -p /etc/NetworkManager/system-connections
  cp -a "$MNT/system-connections/." /etc/NetworkManager/system-connections/ 2>/dev/null
  chmod 600 /etc/NetworkManager/system-connections/* 2>/dev/null
fi
chmod 600 /etc/homeos/tailscale.key /etc/homeos/rdp.creds /etc/homeos/truenas_key 2>/dev/null
# Persistent diagnostics survive a black screen and reboot. Never copy secrets here.
LOGMNT="$MNT/homeos-logs"
mkdir -p "$LOGMNT"
printf '%s\n' "$USBDEV" > /run/homeos-usb-device
printf '%s\n' "$LOGMNT" > /run/homeos-usb-log-dir
{
  date '+%Y-%m-%dT%H:%M:%S%z'
  echo "mounted_device=$USBDEV"
  echo "mountpoint=$MNT"
} >> "$LOGMNT/mount.log" 2>/dev/null || true
sync
 echo "[homeos-mount] config loaded from $USBDEV"
