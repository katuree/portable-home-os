#!/bin/bash
# p1-only-removable.sh — boot the p1-only super-floppy with BOOT_ORDER=0x1 (removable)
# on a VIRTIO BLOCK device (the one with the ESP). This is the decisive test of the
# removable-fallback path without needing a USB controller.
set -uo pipefail
cd "$(dirname "$0")/.."
QEMU='C:/Program files/qemu/qemu-system-x86_64.exe'
cp -f "C:/Program Files/qemu/share/edk2-i386-vars.fd" output/esp-test/rem-vars.fd
# OVMF honors BootOrder via -fw_cfg? No — use the documented nvram method:
# edk2 shell 'reset -startup' uses BootOrder var. Instead use QEMU's '-drive ...bootindex=0'
# which OVMF translates into a Boot#### entry with the right device path (HDD path).
# For removable path, mark the disk as removable (if=ide, media=disc won't take raw hdd).
"$QEMU" -machine q35 \
  -drive if=pflash,format=raw,readonly=on,file="C:/Program Files/qemu/share/edk2-x86_64-code.fd" \
  -drive if=pflash,format=raw,file=output/esp-test/rem-vars.fd \
  -drive file=output/esp-test/p1-only.img,format=raw,if=ide,index=0,media=disk \
  -m 1024 -accel tcg \
  -chardev socket,id=s0,host=127.0.0.1,port=5555,server=on,wait=off,logfile=output/rem-serial.log \
  -serial chardev:s0 -monitor tcp:127.0.0.1:8888,server=on,wait=off -display none > output/rem-qemu.out 2>&1
