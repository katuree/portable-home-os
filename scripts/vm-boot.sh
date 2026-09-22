#!/bin/bash
# Phase 2 driver v2 — donor Alpine ISO under QEMU:
#  - proper OVMF code + writable vars
#  - serial as TCP chardev (127.0.0.1:5555) + logfile
#  - QEMU monitor (127.0.0.1:8888)
#  - VM screen snapshot via monitor to output/vm-screen.png
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd -W)"
QEMU_DIR='C:/Program files/qemu'
QEMU="$QEMU_DIR/qemu-system-x86_64.exe"
ISO="$ROOT/donor/alpine-virt-3.24.1-x86_64.iso"
LOG="$ROOT/output/phase2-serial.log"
mkdir -p "$ROOT/output" "$ROOT/boot/efivars"
VARS="$ROOT/boot/efivars/ovsec.fd"
[ -f "$VARS" ] || cp -f "$QEMU_DIR/share/edk2-i386-vars.fd" "$VARS"
rm -f "$LOG"

"$QEMU" \
  -machine q35 \
  -m 2048 -smp 2 \
  -drive if=pflash,format=raw,readonly=on,file="$QEMU_DIR/share/edk2-x86_64-code.fd" \
  -drive if=pflash,format=raw,file="$VARS" \
  -drive if=ide,media=cdrom,index=2,file="$ISO" \
  -netdev user,id=n0 -device virtio-net-pci,netdev=n0 \
  -chardev socket,id=s0,host=127.0.0.1,port=5555,server=on,wait=off,logfile="$LOG" \
  -serial chardev:s0 \
  -monitor tcp:127.0.0.1:8888,server,nowait \
  -display none "$@" &
echo "QEMU_BG_PID=$!"
