#!/bin/bash
# clean-uefi-run.sh — kill stale QEMU+proxies, start fresh with patched ESP, leave ONE proxy up.
set -uo pipefail
cd "$(dirname "$0")/.."
# kill ALL qemu + python running serial-proxy (robust on this Windows/git-bash)
MSYS2_ARG_CONV_EXCL="*" taskkill /F /IM qemu-system-x86_64.exe 2>/dev/null
for pid in $(MSYS2_ARG_CONV_EXCL="*" netstat -ano | grep -E ":5556" | grep LISTENING | awk '{print $5}' | sort -u); do
  MSYS2_ARG_CONV_EXCL="*" taskkill /PID "$pid" /F 2>/dev/null
done
sleep 2
# fresh vars copy (OVMF may have written junk into it)
cp -f boot/efivars/ovsec-boot.fd boot/efivars/ovsec-boot.bak 2>/dev/null
rm -f boot/efivars/ovsec-boot.fd
QEMU='C:/Program files/qemu/qemu-system-x86_64.exe'
mkdir -p boot/efivars
cp -f "C:/Program Files/qemu/share/edk2-i386-vars.fd" boot/efivars/ovsec-boot.fd
LOG=output/matrix-q35-uefi.log
rm -f "$LOG" 2>/dev/null
nohup "$QEMU" -machine q35 \
  -drive if=pflash,format=raw,readonly=on,file="C:/Program Files/qemu/share/edk2-x86_64-code.fd" \
  -drive if=pflash,format=raw,file=boot/efivars/ovsec-boot.fd \
  -drive if=none,file=output/alpine-ram.img,id=disk0,format=raw -device ide-hd,bus=ide.1,unit=0,drive=disk0,bootindex=0 \
  -m 2048 -smp 2 -accel tcg \
  -netdev user,id=n0 -device virtio-net-pci,netdev=n0 \
  -chardev socket,id=s0,host=127.0.0.1,port=5555,server=on,wait=off,logfile="$LOG" \
  -serial chardev:s0 \
  -monitor tcp:127.0.0.1:8888,server,nowait \
  -display none > output/qemu.out 2>&1 &
sleep 3
nohup python scripts/serial-proxy.py > output/proxy.log 2>&1 &
sleep 3
tail -2 output/proxy.log
