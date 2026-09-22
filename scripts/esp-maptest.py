#!/usr/bin/env python3
"""esp-maptest.py — the DECISIVE test for your hypothesis.
Mount the REAL two-partition alpine-ram.img as a virtio disk under pristine OVMF,
open the EFI shell, and check whether `fs0:` maps the ESP.
- fs0: maps -> FAT32 writer OK; problem is MBR partition entry/geometry/vars
- no fs0:   -> OVMF's FAT driver rejects your bytes; your hypothesis confirmed
"""
import os, shutil, socket, subprocess, time
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
Q = r"C:/Program files/qemu/qemu-system-x86_64.exe"
IMG = os.path.join(ROOT, "output", "alpine-ram.img")
VARS = os.path.join(ROOT, "output", "esp-test", "maptest-vars.fd")
LOG = os.path.join(ROOT, "output", "maptest-serial.log")
shutil.copy(r"C:/Program Files/qemu/share/edk2-i386-vars.fd", VARS)
if os.path.exists(LOG): os.remove(LOG)
p = subprocess.Popen([Q, "-machine", "q35",
    "-drive", "if=pflash,format=raw,readonly=on,file=C:/Program Files/qemu/share/edk2-x86_64-code.fd",
    "-drive", "if=pflash,format=raw,file=" + VARS,
    "-drive", f"file={IMG},format=raw,if=virtio",
    "-m", "1024", "-accel", "tcg",
    "-chardev", f"socket,id=s0,host=127.0.0.1,port=5558,server=on,wait=off,logfile={LOG}",
    "-serial", "chardev:s0", "-monitor", "tcp:127.0.0.1:8890,server=on,wait=off",
    "-display", "none"], stdout=subprocess.DEVNULL, stderr=subprocess.STDOUT)
print("pid", p.pid)
time.sleep(48)
import re
log = open(LOG, "rb").read().decode(errors="replace")
print("=== mapping table ===")
print("\n".join(l for l in log.splitlines() if any(k in l for k in ("FS0","BLK","HD(","Mapping"))))
print("=== Boot entries ===")
print("\n".join(l for l in log.splitlines() if "Boot0" in l))
# drive shell
s = socket.create_connection(("127.0.0.1", 5558), timeout=8)
def rr(t=4):
    s.settimeout(t); d=b""
    try:
        while True:
            c=s.recv(4096)
            if not c: break
            d+=c
    except socket.timeout: pass
    return re.sub(r"\x1b\[[0-9;?]*[A-Za-z]|\x1b\][^\x07]*\x07","",d.decode(errors="replace")).replace("\r","")
rr(2)
for c in ["fs0:", "dir \\EFI\\BOOT"]:
    s.sendall((c+"\r").encode()); time.sleep(2)
    print(">>>", c, "=>", rr(6)[-300:])
