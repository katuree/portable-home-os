#!/bin/bash
# p1-only-boot.sh — boot the p1-only super-floppy image under pristine OVMF vars.
# Tests whether OVMF maps the ESP when it's the ENTIRE disk (whole-LBA0 = VBR).
set -uo pipefail
cd "$(dirname "$0")/.."
QEMU='C:/Program files/qemu/qemu-system-x86_64.exe'
cp -f "C:/Program Files/qemu/share/edk2-i386-vars.fd" output/esp-test/pristine-vars.fd
"$QEMU" -machine q35 \
  -drive if=pflash,format=raw,readonly=on,file="C:/Program Files/qemu/share/edk2-x86_64-code.fd" \
  -drive if=pflash,format=raw,file=output/esp-test/pristine-vars.fd \
  -drive file=output/esp-test/p1-only.img,format=raw,if=virtio \
  -m 1024 -accel tcg \
  -chardev socket,id=s0,host=127.0.0.1,port=5555,server=on,wait=off,logfile=output/p1only-serial.log \
  -serial chardev:s0 -monitor tcp:127.0.0.1:8888,server=on,wait=off -display none > output/p1only-qemu.out 2>&1
