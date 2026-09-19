#!/bin/bash
# Phase 2 — boot the donor Alpine virt ISO in QEMU with serial logging.
# Usage: scripts/phase2-boot.sh [extra qemu args]
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
QEMU="/c/Program files/qemu/qemu-system-x86_64.exe"
ISO="$ROOT/donor/alpine-virt-3.24.1-x86_64.iso"
LOG="$ROOT/output/phase2-serial.log"
mkdir -p "$ROOT/output"
rm -f "$LOG"
# -accel tcg: nested virt unreliable on this host; UEFI via edk2 i386 code
"$QEMU" \
  -m 2048 -smp 2 \
  -cdrom "$ISO" \
  -boot d \
  -netdev user,id=n0 -device virtio-net-pci,netdev=n0 \
  -serial file:"$LOG" -display none \
  -monitor none \
  "$@" &
echo "QEMU_PID=$!"
echo "LOG=$LOG"
