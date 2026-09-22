#!/bin/bash
# boot-filesink.sh — one matrix combo with the serial log written by QEMU
# itself (`-serial file:...`), no socket and no proxy in the capture path.
# Usage: bash scripts/boot-filesink.sh q35-uefi|pc-uefi|q35-bios|pc-bios [disk]
# Passive boot-log capture only; verify greps the file. This removes the
# interactive-serial-proxy class of measurement artifacts (wedged proxy,
# misaligned reads, echoed args) from evidence collection.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd -W)"
QEMU_DIR='C:/Program files/qemu'
QEMU="$QEMU_DIR/qemu-system-x86_64.exe"
DISK="${2:-$ROOT/output/alpine-ram.img}"
COMBO="${1:?usage: boot-filesink.sh q35-uefi|pc-uefi|q35-bios|pc-bios [disk]}"
LOG="$ROOT/output/fs-$COMBO.log"
RESULTS="$ROOT/output/matrix-results.txt"

VARS="$ROOT/boot/efivars/ovsec-fs.fd"   # FRESH vars per build: no stale Boot#### memory
mkdir -p "$ROOT/boot/efivars"
cp -f "$QEMU_DIR/share/edk2-i386-vars.fd" "$VARS"

case "$COMBO" in
  q35-bios) M=(-machine q35 -drive if=none,file="$DISK",id=disk0 -device ide-hd,bus=ide.0,unit=0,drive=disk0,bootindex=0) ;;
  pc-bios)  M=(-machine pc  -drive if=none,file="$DISK",id=disk0 -device ide-hd,bus=ide.0,unit=0,drive=disk0,bootindex=0) ;;
  q35-uefi) M=(-machine q35 -drive if=pflash,format=raw,readonly=on,file="$QEMU_DIR/share/edk2-x86_64-code.fd" -drive if=pflash,format=raw,file="$VARS" -drive if=none,file="$DISK",id=disk0 -device ide-hd,bus=ide.1,unit=0,drive=disk0,bootindex=0) ;;
  pc-uefi)  M=(-machine pc  -drive if=pflash,format=raw,readonly=on,file="$QEMU_DIR/share/edk2-x86_64-code.fd" -drive if=pflash,format=raw,file="$VARS" -drive if=none,file="$DISK",id=disk0 -device ide-hd,bus=ide.0,unit=0,drive=disk0,bootindex=0) ;;
  *) echo "unknown combo $COMBO"; exit 2 ;;
esac

# kill leftovers (one taskkill per call is the approved pattern on this host)
pkill -f serial-proxy.py 2>/dev/null
taskkill -F -IM qemu-system-x86_64.exe 2>/dev/null
sleep 1
rm -f "$LOG"

"$QEMU" "${M[@]}" \
  -m 2048 -smp 2 -accel tcg \
  -netdev user,id=n0 -device virtio-net-pci,netdev=n0 \
  -serial "file:$LOG" \
  -display none \
  -pidfile "$ROOT/output/fs-qemu.pid" &
QPID=$!
echo "qemu pid=$QPID combo=$COMBO log=$LOG (file sink, no proxy)"

# wait for login prompt up to 9 min, watching ONLY the file
for i in $(seq 1 180); do
  sleep 3
  if grep -q "login:" "$LOG" 2>/dev/null; then break; fi
done

echo "=== verdict for $COMBO (file-sink evidence) ===" | tee -a "$RESULTS"
if grep -q "login:" "$LOG" 2>/dev/null; then
  echo "BOOT PASS: login prompt reached. key lines:" | tee -a "$RESULTS"
  grep -a -i -E "grub|efi|boot|state|homeos" "$LOG" | head -25 | tee -a "$RESULTS"
else
  echo "BOOT FAIL: no login prompt in 9 min. tail:" | tee -a "$RESULTS"
  tail -c 2000 "$LOG" | tee -a "$RESULTS"
fi

taskkill -F -PID $QPID 2>/dev/null
true
