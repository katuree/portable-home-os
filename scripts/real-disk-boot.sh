#!/bin/bash
# real-disk-boot.sh — two-partition alpine-ram.img under pristine OVMF (fresh vars copy),
# ports 5557/8889 so it never collides with the p1-only VM.
set -uo pipefail
cd "$(dirname "$0")/.."
QEMU='C:/Program files/qemu/qemu-system-x86_64.exe'
cp -f "C:/Program Files/qemu/share/edk2-i386-vars.fd" output/esp-test/real-vars.fd
rm -f output/real-serial.log
"$QEMU" -machine q35 \
  -drive if=pflash,format=raw,readonly=on,file="C:/Program Files/qemu/share/edk2-x86_64-code.fd" \
  -drive if=pflash,format=raw,file=output/esp-test/real-vars.fd \
  -drive file=output/alpine-ram.img,format=raw,if=virtio \
  -m 1024 -accel tcg \
  -chardev socket,id=s0,host=127.0.0.1,port=5557,server=on,wait=off,logfile=output/real-serial.log \
  -serial chardev:s0 -monitor tcp:127.0.0.1:8889,server=on,wait=off -display none > output/real-qemu.out 2>&1
