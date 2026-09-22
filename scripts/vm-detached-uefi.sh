#!/bin/bash
# vm-detached-uefi.sh — start q35-UEFI QEMU + serial-proxy detached (nohup), survive harness exit.
set -uo pipefail
cd "$(dirname "$0")/.."
taskkill //F //IM qemu-system-x86_64.exe 2>/dev/null
pkill -f serial-proxy 2>/dev/null
sleep 1
QEMU='C:/Program files/qemu/qemu-system-x86_64.exe'
VARS=boot/efivars/ovsec-boot.fd
LOG=output/matrix-q35-uefi.log
rm -f "$LOG"
nohup "$QEMU" -machine q35 \
  -drive if=pflash,format=raw,readonly=on,file="C:/Program Files/qemu/share/edk2-x86_64-code.fd" \
  -drive if=pflash,format=raw,file="$VARS" \
  -drive if=none,file=output/alpine-ram.img,id=disk0,format=raw -device ide-hd,bus=ide.1,unit=0,drive=disk0,bootindex=0 \
  -m 2048 -smp 2 -accel tcg \
  -netdev user,id=n0 -device virtio-net-pci,netdev=n0 \
  -chardev socket,id=s0,host=127.0.0.1,port=5555,server=on,wait=off,logfile="$LOG" \
  -serial chardev:s0 \
  -monitor tcp:127.0.0.1:8888,server,nowait \
  -display none > output/qemu.out 2>&1 &
sleep 2
nohup python scripts/serial-proxy.py > output/proxy.log 2>&1 &
sleep 4
tail -2 output/proxy.log
echo "started. drive with: python scripts/sp.py cmd <text>"
