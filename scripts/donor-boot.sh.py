#!/usr/bin/env python3
"""donor-boot.sh — boot the donor alpine-virt ISO via OVMF and capture whether OVMF
creates an FS0 for its ESP. Decisive: donor ESP layout (known-good) vs mine.
ISO: donor/alpine-virt-3.24.1-x86_64.iso. Ports 5558/8890."""
import os, subprocess, time
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
Q = r"C:/Program files/qemu/qemu-system-x86_64.exe"
ISO = os.path.join(ROOT, "donor", "alpine-virt-3.24.1-x86_64.iso")
VARS = os.path.join(ROOT, "output", "esp-test", "donor-boot-vars.fd")
LOG = os.path.join(ROOT, "output", "donor-boot-serial.log")
import shutil
shutil.copy(r"C:/Program Files/qemu/share/edk2-i386-vars.fd", VARS)
if os.path.exists(LOG): os.remove(LOG)
args = [Q, "-machine", "q35",
        "-drive", "if=pflash,format=raw,readonly=on,file=C:/Program Files/qemu/share/edk2-x86_64-code.fd",
        "-drive", "if=pflash,format=raw,file=" + VARS,
        "-cdrom", ISO,
        "-m", "1024", "-accel", "tcg",
        "-chardev", f"socket,id=s0,host=127.0.0.1,port=5558,server=on,wait=off,logfile={LOG}",
        "-serial", "chardev:s0",
        "-monitor", "tcp:127.0.0.1:8890,server=on,wait=off", "-display", "none"]
p = subprocess.Popen(args, stdout=subprocess.DEVNULL, stderr=subprocess.STDOUT)
print("donor-boot pid", p.pid)
