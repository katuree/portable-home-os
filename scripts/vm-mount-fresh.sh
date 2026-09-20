#!/bin/bash
# vm-mount-fresh.sh — remount the LIVE sda2 (new partition) cleanly at /mnt/root.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd -W)"
bash "$ROOT/scripts/vm-run.sh" "umount -R /mnt/root 2>/dev/null; mkdir -p /mnt/root /mnt/esp; mount /dev/sda2 /mnt/root && mount /dev/sda1 /mnt/esp; ls /mnt/root/usr/bin/homeos-statusd && echo FRESH_MOUNT_OK" 25