#!/bin/bash
# vm-boot-uefi.sh — cold-boot the installed image under q35+UEFI via its OWN
# on-disk bootloader chain (no -kernel). Serial 5555 + logfile evidence.
#   efivars: boot/efivars/ovsec-boot.fd (fresh copy each run for clean UEFI probe)
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd -W)"
QEMU_DIR='C:/Program files/qemu'
QEMU="$QEMU_DIR/qemu-system-x86_64.exe"
DISK="${DISK:-$ROOT/output/alpine-ram.img}"
LOG="$ROOT/output/vm-uefi.log"
VARS="$ROOT/boot/efivars/ovsec-run.fd"
rm -f "$LOG" "$VARS"
mkdir -p "$ROOT/boot/efivars"
cp -f "$ROOT/boot/efivars/ovsec.fd" "$VARS" 2>/dev/null || cp -f "$QEMU_DIR/share/edk2-i386-vars.fd" "$VARS"
"$QEMU" \
  -machine q35 -accel tcg -m 2048 -smp 2 \
  -drive if=pflash,format=raw,readonly=on,file="$QEMU_DIR/share/edk2-x86_64-code.fd" \
  -drive if=pflash,format=raw,file="$VARS" \
  -drive if=none,file="$DISK",format=raw,id=disk0 \
  -device ide-hd,bus=ide.1,unit=0,drive=disk0,bootindex=0 \
  -netdev user,id=n0 -device virtio-net-pci,netdev=n0 \
  -chardev socket,id=s0,host=127.0.0.1,port=5555,server=on,wait=off,logfile="$LOG" \
  -serial chardev:s0 \
  -monitor tcp:127.0.0.1:8888,server,nowait \
  -display none &
echo "QEMU_BG_PID=$! log=$LOG"
