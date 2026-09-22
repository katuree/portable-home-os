#!/bin/bash
# Boot the installed image via its own GRUB on the disk (tests the real boot chain).
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd -W)"
QEMU_DIR='C:/Program files/qemu'
QEMU="$QEMU_DIR/qemu-system-x86_64.exe"
LOG="$ROOT/output/boot-serial.log"
DISK="$ROOT/output/alpine-ram.img"
VARS="$ROOT/boot/efivars/ovsec-boot.fd"
mkdir -p "$ROOT/boot/efivars"
rm -f "$LOG"
[ -f "$VARS" ] || cp -f "$QEMU_DIR/share/edk2-i386-vars.fd" "$VARS"
"$QEMU" \
  -machine q35 -accel tcg \
  -m 2048 -smp 2 \
  -drive if=pflash,format=raw,readonly=on,file="$QEMU_DIR/share/edk2-x86_64-code.fd" \
  -drive if=pflash,format=raw,file="$VARS" \
  -drive if=none,file="$DISK",id=disk0 \
  -device ide-hd,bus=ide.1,unit=0,drive=disk0,bootindex=0 \
  -netdev user,id=n0 -device virtio-net-pci,netdev=n0 \
  -chardev socket,id=s0,host=127.0.0.1,port=5555,server=on,wait=off,logfile="$LOG" \
  -serial chardev:s0 \
  -monitor tcp:127.0.0.1:8888,server,nowait \
  -display none "$@" &
echo "QEMU_BG_PID=$!"
