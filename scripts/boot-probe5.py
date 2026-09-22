#!/usr/bin/env python3
"""boot-probe5.py — q35+UEFI: boot with pflash2 (the disk image as pflash2, 
not as SATA). Alternative approach: use -drive with 'format=raw' and 
'if=ide' to make OVMF see it as a CD-ROM-like removable device, or try 
the 'bootindex' on a 'ide-cd' drive."""
import os, subprocess, socket, sys, time, shutil

ROOT = r"G:\Obsidian_Vaults\Mugen\Projects\portable-home-os"
sys.path.insert(0, os.path.join(ROOT, "scripts"))
import esp_guard

Q = r"C:\Program files\qemu\qemu-system-x86_64.exe"
CODE = r"C:\Program files\qemu\share\edk2-x86_64-code.fd"
VARSF = os.path.join(ROOT, "boot", "efivars", "ovsec-probe5.fd")
DISK = os.path.join(ROOT, "output", "alpine-ram.img")
LOGF = os.path.join(ROOT, "output", "probe5.log")

esp_guard.require(DISK, 2048, 409600)

subprocess.run(["taskkill", "-F", "-IM", "qemu-system-x86_64.exe"], capture_output=True)
time.sleep(1)
shutil.copyfile(r"C:\Program files\qemu\share\edk2-i386-vars.fd", VARSF)
try: os.remove(LOGF)
except FileNotFoundError: pass

# Key insight: try booting with the disk as a bootable IDE drive but
# using the 'bootindex' correctly AND also try the 'removable' approach.
# For now, let's use 'if=ide' without 'if=none' — QEMU will auto-assign.
# Also try with '-boot order=c' to prioritize the first drive.
args = [Q, "-machine", "q35",
        "-drive", f"if=pflash,format=raw,readonly=on,file={CODE}",
        "-drive", f"if=pflash,format=raw,file={VARSF}",
        "-drive", f"if=ide,media=disk,file={DISK},format=raw",
        "-m", "2048", "-smp", "2", "-accel", "tcg",
        "-serial", f"file:{LOGF}",
        "-chardev", "socket,id=s1,host=127.0.0.1,port=5564,server=on,wait=off",
        "-serial", "chardev:s1",
        "-monitor", "tcp:127.0.0.1:8895,server,nowait",
        "-display", "none",
        "-boot", "order=c"]
proc = subprocess.Popen(args)
print("qemu pid", proc.pid)

def wait_shell(timeout=300):
    t0 = time.time()
    while time.time() - t0 < timeout:
        try:
            with open(LOGF, errors="replace") as f:
                txt = f.read()
                if "Shell>" in txt: return ("shell", txt)
                if "Boot0000\|Boot0001\|Boot0002\|BdsDxe\|BdsLoad" in txt:
                    return ("bds", txt)
        except FileNotFoundError: pass
        time.sleep(2)
    return ("timeout", None)

status, txt = wait_shell()
print("status:", status)
if status == "shell":
    # From shell, try:
    # 1. bcfg boot dump — show all boot entries
    # 2. bcfg boot add 0 FS0:\EFI\BOOT\BOOTX64.EFI "HomeOS" — add our entry
    # 3. then exit and see if it boots
    s = socket.create_connection(("127.0.0.1", 5564), timeout=10)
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
    try:
        drain()
        s.sendall(b"\r"); time.sleep(4)
        s.sendall(b"bcfg boot dump\r"); time.sleep(5)
        drain()
        s.sendall(b"bcfg boot add 0 FS0:\\EFI\\BOOT\\BOOTX64.EFI \"HomeOS\"\r"); time.sleep(5)
        drain()
        s.sendall(b"bcfg boot dump\r"); time.sleep(5)
        drain()
        s.sendall(b"exit\r"); time.sleep(30)
    finally:
        s.close()
    subprocess.run(["taskkill", "-F", "-IM", "qemu-system-x86_64.exe"], capture_output=True)
    with open(LOGF, errors="replace") as f:
        log = f.read()
    print("LOG chars:", len(log))
    for line in log.splitlines():
        if any(k in line for k in ("bcfg\|Boot\|BdsDxe\|BdsLoad\|error\|Error\|Fail\|fail\|Loading\|FS0\|FS1")):
            print("|", line.strip()[:220])
else:
    with open(LOGF, errors="replace") as f:
        txt = f.read()
    print("LOG chars:", len(txt))
    for line in txt.splitlines()[:100]:
        print("|", line.strip()[:220])

print("LOG:", LOGF)
