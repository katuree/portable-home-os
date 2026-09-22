#!/usr/bin/env python3
"""dmp-blk.py — run `dmp <BLK> <LBA> <BYTES>` in the UEFI shell; output lands
in the serial FILE sink (full fidelity). esp_guard gates the boot."""
import os, subprocess, socket, sys, time, shutil

ROOT = r"G:\Obsidian_Vaults\Mugen\Projects\portable-home-os"
sys.path.insert(0, os.path.join(ROOT, "scripts"))
import esp_guard

Q = r"C:\Program files\qemu\qemu-system-x86_64.exe"
CODE = r"C:\Program files\qemu\share\edk2-x86_64-code.fd"
VARSF = os.path.join(ROOT, "boot", "efivars", "ovsec-dmpb.fd")
DISK = os.path.join(ROOT, "output", "alpine-ram.img")
LOGF = os.path.join(ROOT, "output", "dmp-blk.log")

esp_guard.require(DISK, 2048, 409600)
blk = sys.argv[1] if len(sys.argv) > 1 else "BLK1"
lba = sys.argv[2] if len(sys.argv) > 2 else "0"
nb  = sys.argv[3] if len(sys.argv) > 3 else "512"

subprocess.run(["taskkill", "-F", "-IM", "qemu-system-x86_64.exe"], capture_output=True)
time.sleep(1)
shutil.copyfile(r"C:\Program files\qemu\share\edk2-i386-vars.fd", VARSF)
try: os.remove(LOGF)
except FileNotFoundError: pass

args = [Q, "-machine", "q35",
        "-drive", f"if=pflash,format=raw,readonly=on,file={CODE}",
        "-drive", f"if=pflash,format=raw,file={VARSF}",
        "-drive", f"if=none,file={DISK},format=raw,id=disk0",
        "-device", "ide-hd,bus=ide.1,unit=0,drive=disk0,bootindex=0",
        "-m", "2048", "-smp", "2", "-accel", "tcg",
        "-serial", f"file:{LOGF}",
        "-chardev", "socket,id=s1,host=127.0.0.1,port=5563,server=on,wait=off",
        "-serial", "chardev:s1",
        "-monitor", "tcp:127.0.0.1:8894,server,nowait",
        "-display", "none"]
proc = subprocess.Popen(args)

def wait_shell(timeout=300):
    t0 = time.time()
    while time.time() - t0 < timeout:
        try:
            with open(LOGF, errors="replace") as f:
                if "Shell>" in f.read(): return True
        except FileNotFoundError: pass
        time.sleep(2)
    return False

ok = wait_shell()
print("shell" if ok else "NO SHELL")
if ok:
    try:
        s = socket.create_connection(("127.0.0.1", 5563), timeout=10); s.settimeout(2)
        s.sendall(b"\r"); time.sleep(4)          # clear startup.nsh countdown
        s.sendall(b"map -r\r"); time.sleep(3)
        s.sendall(("dmp %s %s %s\r" % (blk, lba, nb)).encode()); time.sleep(8)
        s.close()
    finally:
        subprocess.run(["taskkill", "-F", "-IM", "qemu-system-x86_64.exe"], capture_output=True)
print("evidence in %s" % LOGF)
