#!/bin/bash
# Phase 3 driver: Alpine RAM-install build. SATA (ahci) data disk => /dev/sda.
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd -W)"
QEMU_DIR='C:/Program files/qemu'
QEMU="$QEMU_DIR/qemu-system-x86_64.exe"
ISO="$ROOT/donor/alpine-virt-3.24.1-x86_64.iso"
K="$ROOT/output/test2/vmlinuz-virt"
I="$ROOT/output/test2/initramfs-virt"
LOG="$ROOT/output/phase3-serial.log"
DISK="$ROOT/output/alpine-ram.img"
mkdir -p "$ROOT/output"
rm -f "$LOG"
[ -f "$DISK" ] || "$QEMU_DIR/qemu-img.exe" create -f raw "$DISK" 1600M >/dev/null
"$QEMU" \
  -machine q35 -accel tcg \
  -m 2048 -smp 2 \
  -kernel "$K" -initrd "$I" \
  -append "modules=loop,squashfs,sd-mod,usb-storage,ahci quiet ip=dhcp console=ttyS0,115200" \
  -cdrom "$ISO" \
  -drive if=none,file="$DISK",id=disk0 \
  -device ide-hd,bus=ide.1,unit=0,drive=disk0 \
  -netdev user,id=n0 -device virtio-net-pci,netdev=n0 \
  -chardev socket,id=s0,host=127.0.0.1,port=5555,server=on,wait=off,logfile="$LOG" \
  -serial chardev:s0 \
  -monitor tcp:127.0.0.1:8888,server,nowait \
  -display none "$@" &
echo "QEMU_BG_PID=$!"
