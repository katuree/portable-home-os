#!/bin/bash
# Boot the installed image (sda) directly via kernel+initrd (no firmware needed).
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd -W)"
QEMU_DIR='C:/Program files/qemu'
QEMU="$QEMU_DIR/qemu-system-x86_64.exe"
K="$ROOT/output/test2/vmlinuz-virt"
I="$ROOT/output/test2/initramfs-virt"
LOG="$ROOT/output/boot-serial.log"
DISK="$ROOT/output/alpine-ram.img"
rm -f "$LOG"
"$QEMU" \
  -machine q35 -accel tcg \
  -m 2048 -smp 2 \
  -kernel "$K" -initrd "$I" \
  -append "root=/dev/sda3 rootfstype=ext4 rw console=ttyS0,115200" \
  -drive if=none,file="$DISK",id=disk0 \
  -device ide-hd,bus=ide.1,unit=0,drive=disk0 \
  -netdev user,id=n0 -device virtio-net-pci,netdev=n0 \
  -chardev socket,id=s0,host=127.0.0.1,port=5555,server=on,wait=off,logfile="$LOG" \
  -serial chardev:s0 \
  -monitor tcp:127.0.0.1:8888,server,nowait \
  -display none "$@" &
echo "QEMU_BG_PID=$!"
