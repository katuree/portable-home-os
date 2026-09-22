#!/usr/bin/env python3
"""dir-check.py — in the UEFI shell, run `dir FS0:\EFI\BOOT\` and `dir FS0:\` to see what's actually visible."""
import os, subprocess, socket, sys, time, shutil

ROOT = r"G:\Obsidian_Vaults\Mugen\Projects\portable-home-os"
sys.path.insert(0, os.path.join(ROOT, "scripts"))
import esp_guard

Q = r"C:\Program files\qemu\qemu-system-x86_64.exe"
CODE = r"C:\Program files\qemu\share\edk2-x86_64-code.fd"
VARSF = os.path.join(ROOT, "boot", "efivars", "ovsec-dir.fd")
DISK = os.path.join(ROOT, "output", "alpine-ram.img")
LOGF = os.path.join(ROOT, "output", "dir-check.log")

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
        "-chardev", "socket,id=s1,host=127.0.0.1,port=5565,server=on,wait=off",
        "-serial", "chardev:s1",
        "-monitor", "tcp:127.0.0.1:8896,server,nowait",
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
    s = socket.create_connection(("127.0.0.1", 5565), timeout=10)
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
        print("=== DIR FS0:\\ ===")
        out = cmd("dir FS0:\\", 5)
        print(out.strip())
        print("=== DIR FS0:\\EFI\\ ===")
        out = cmd("dir FS0:\\EFI\\", 5)
        print(out.strip())
        print("=== DIR FS0:\\EFI\\BOOT\\ ===")
        out = cmd("dir FS0:\\EFI\\BOOT\\", 5)
        print(out.strip())
        print("=== DIR FS0:\\EFI\\BOOT\\BOOTX64.EFI ===")
        out = cmd("dir FS0:\\EFI\\BOOT\\BOOTX64.EFI", 5)
        print(out.strip())
        # Try the shorter path
        print("=== DIR FS0:\\EFI\\BOOT\\BOOTX64. ===")
        out = cmd("dir FS0:\\EFI\\BOOT\\BOOTX64.", 5)
        print(out.strip())
        s.close()
    finally:
        subprocess.run(["taskkill", "-F", "-IM", "qemu-system-x86_64.exe"], capture_output=True)
print("LOG:", LOGF)
