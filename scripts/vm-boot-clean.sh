#!/bin/bash
# vm-boot-clean.sh — boot the installed disk image its own way (no -kernel),
# so the on-disk bootloader decides everything (tests the REAL boot chain).
#   vm-boot-clean.sh [pc|q35]   (pc = BIOS/SYSLINUX chain, q35 = UEFI/OVMF chain)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd -W)"
MODE="${1:-pc}"
QEMU_DIR='C:/Program files/qemu'
QEMU="$QEMU_DIR/qemu-system-x86_64.exe"
DISK="$ROOT/output/alpine-ram.img"
LOG="$ROOT/output/bootclean-$MODE.log"
rm -f "$LOG"
if [ "$MODE" = q35 ]; then
  VARS="$ROOT/boot/efivars/ovsec-boot.fd"
  mkdir -p "$ROOT/boot/efivars"
  [ -f "$VARS" ] || cp -f "$QEMU_DIR/share/edk2-i386-vars.fd" "$VARS"
  "$QEMU" -machine q35 -accel tcg -m 2048 -smp 2 \
    -drive if=pflash,format=raw,readonly=on,file="$QEMU_DIR/share/edk2-x86_64-code.fd" \
    -drive if=pflash,format=raw,file="$VARS" \
    -drive if=none,file="$DISK",format=raw,id=disk0 \
    -device ide-hd,bus=ide.0,unit=0,drive=disk0,bootindex=0 \
    -netdev user,id=n0 -device virtio-net-pci,netdev=n0 \
    -chardev socket,id=s0,host=127.0.0.1,port=5555,server=on,wait=off,logfile="$LOG" \
    -serial chardev:s0 -monitor tcp:127.0.0.1:8888,server,nowait -display none &
else
  "$QEMU" -machine q35 -accel tcg -m 2048 -smp 2 \
    -drive if=none,file="$DISK",format=raw,id=disk0 \
    -device ide-hd,bus=ide.0,unit=0,drive=disk0,bootindex=0 \
    -netdev user,id=n0 -device virtio-net-pci,netdev=n0 \
    -chardev socket,id=s0,host=127.0.0.1,port=5555,server=on,wait=off,logfile="$LOG" \
    -serial chardev:s0 -monitor tcp:127.0.0.1:8888,server,nowait -display none &
fi
echo "QEMU_BG_PID=$! mode=$MODE log=$LOG"
