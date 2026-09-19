#!/bin/bash
# TEST 2a: direct kernel+initrd boot of donor Alpine (bypasses EFI/grub).
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd -W)"
QEMU_DIR='C:/Program files/qemu'
QEMU="$QEMU_DIR/qemu-system-x86_64.exe"
ISO="$ROOT/donor/alpine-virt-3.24.1-x86_64.iso"
K="$ROOT/output/test2/vmlinuz-virt"
I="$ROOT/output/test2/initramfs-virt"
LOG="$ROOT/output/phase2-serial.log"
mkdir -p "$ROOT/output"
rm -f "$LOG"
# append initrd arg for Linux; QEMU -initrd handles the load.
"$QEMU" \
  -machine q35 -accel tcg \
  -m 2048 -smp 2 \
  -kernel "$K" -initrd "$I" \
  -append "modules=loop,squashfs,sd-mod,usb-storage quiet ip=dhcp console=ttyS0,115200" \
  -cdrom "$ISO" \
  -netdev user,id=n0 -device virtio-net-pci,netdev=n0 \
  -chardev socket,id=s0,host=127.0.0.1,port=5555,server=on,wait=off,logfile="$LOG" \
  -serial chardev:s0 \
  -monitor tcp:127.0.0.1:8888,server,nowait \
  -display none "$@" &
echo "QEMU_BG_PID=$!"
