#!/bin/bash
# Boot image with QEMU monitor ONLY (no serial chardev hog) — drive via monitor sendkeys.
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd -W)"
QEMU_DIR='C:/Program files/qemu'
QEMU="$QEMU_DIR/qemu-system-x86_64.exe"
LOG="$ROOT/output/boot-serial.log"
DISK="$ROOT/output/alpine-ram.img"
rm -f "$LOG"
"$QEMU" \
  -machine q35 -accel tcg \
  -m 2048 -smp 2 \
  -drive if=none,file="$DISK",id=disk0 \
  -device ide-hd,bus=ide.0,unit=0,drive=disk0,bootindex=0 \
  -netdev user,id=n0,hostfwd=tcp::13389-:3389 -device virtio-net-pci,netdev=n0 \
  -monitor tcp:127.0.0.1:8888,server,nowait \
  -display none "$@" &
echo "QEMU_BG_PID=$!"
