#!/usr/bin/env python3
"""probe-blk1.py — use the UEFI shell to read BLK1 directly as a raw block
device: `dmap FS0: BLK1` or just `fsinfo FS0:` to get filesystem metadata."""
import os, subprocess, socket, sys, time, shutil

ROOT = r"G:\Obsidian_Vaults\Mugen\Projects\portable-home-os"
sys.path.insert(0, os.path.join(ROOT, "scripts"))
import esp_guard

Q = r"C:\Program files\qemu\qemu-system-x86_64.exe"
CODE = r"C:\Program files\qemu\share\edk2-x86_64-code.fd"
VARSF = os.path.join(ROOT, "boot", "efivars", "ovsec-probeblk.fd")
DISK = os.path.join(ROOT, "output", "alpine-ram.img")
LOGF = os.path.join(ROOT, "output", "probe-blk1.log")

esp_guard.require(DISK, 2048, 409600)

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
        "-chardev", "socket,id=s1,host=127.0.0.1,port=5566,server=on,wait=off",
        "-serial", "chardev:s1",
        "-monitor", "tcp:127.0.0.1:8897,server,nowait",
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
    s = socket.create_connection(("127.0.0.1", 5566), timeout=10)
    s.settimeout(2)
    def drain():
        out = ""
        try:
            while True:
                d = s.recv(65536)
                if not d: break
                out += d.decode(errors="replace")
        except socket.timeout: pass
        return out
    def cmd(line, settle=4):
        before = os.path.getsize(LOGF)
        s.sendall(line.encode() + b"\r")
        time.sleep(settle)
        after = os.path.getsize(LOGF)
        with open(LOGF, errors="replace") as f:
            return f.read()[before:]
    try:
        drain()
        s.sendall(b"\r"); time.sleep(3)
        print("=== FSINFO FS0: ===")
        out = cmd("fsinfo FS0:", 5)
        print(out.strip())
        print("=== FSINFO FS1: ===")
        out = cmd("fsinfo FS1:", 5)
        print(out.strip())
        print("=== MAP -r ===")
        out = cmd("map -r", 5)
        print(out.strip())
        # Try mapping to a specific device path
        print("=== MAP -c FS0: ===")
        out = cmd("map -c FS0:", 5)
        print(out.strip())
        # Try accessing BLK1 directly
        print("=== BLOCKIO BLK1 ===")
        out = cmd("blockio BLK1:", 5)
        print(out.strip())
        s.close()
    finally:
        subprocess.run(["taskkill", "-F", "-IM", "qemu-system-x86_64.exe"], capture_output=True)
print("LOG:", LOGF)
