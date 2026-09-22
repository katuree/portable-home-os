#!/usr/bin/env python3
"""boot-probe4.py — q35+UEFI decisive test: launch \EFI\BOOT\BOOTX64.EFI
directly from the mapped ESP (FS0). If GRUB comes up, disk is bootable and the
problem is purely firmware enrollment. If "not found", firmware's FS sees a
different byte view than the host file — compare with the BLK1 0-offset dmp.
Liveness-gated cmd(); esp_guard gates the boot."""
import os, subprocess, socket, sys, time, shutil

ROOT = r"G:\Obsidian_Vaults\Mugen\Projects\portable-home-os"
sys.path.insert(0, os.path.join(ROOT, "scripts"))
import esp_guard

Q = r"C:\Program files\qemu\qemu-system-x86_64.exe"
CODE = r"C:\Program files\qemu\share\edk2-x86_64-code.fd"
VARSF = os.path.join(ROOT, "boot", "efivars", "ovsec-probe4.fd")
DISK = os.path.join(ROOT, "output", "alpine-ram.img")
LOGF = os.path.join(ROOT, "output", "fs-q35-uefi4.log")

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
        "-chardev", "socket,id=s1,host=127.0.0.1,port=5561,server=on,wait=off",
        "-serial", "chardev:s1",
        "-monitor", "tcp:127.0.0.1:8892,server,nowait",
        "-display", "none"]
proc = subprocess.Popen(args)
print("qemu pid", proc.pid)

def wait_shell(timeout=300):
    t0 = time.time()
    while time.time() - t0 < timeout:
        try:
            with open(LOGF, errors="replace") as f:
                if "Shell>" in f.read(): return True
        except FileNotFoundError: pass
        time.sleep(2)
    return False

if not wait_shell():
    print("!! shell not reached")
    proc.terminate(); sys.exit(1)
print("shell up")

s = socket.create_connection(("127.0.0.1", 5561), timeout=10)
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

def cmd(line, settle=4.0, retries=2):
    for attempt in range(retries + 1):
        before = os.path.getsize(LOGF) if os.path.exists(LOGF) else 0
        s.sendall(line.encode() + b"\r")
        time.sleep(settle)
        with open(LOGF, errors="replace") as f:
            f.seek(before); delta = f.read()
        drain()
        if "not recognized" in delta and attempt < retries:
            s.sendall(b"\r"); time.sleep(2)
            continue
        print("== %s ==" % line)
        print("file:", delta[-1400:] if delta.strip() else "(nothing)")
        return delta

def tail(n=2500):
    with open(LOGF, errors="replace") as f:
        f.seek(max(0, os.path.getsize(LOGF) - n))
        return f.read()

try:
    drain()
    s.sendall(b"\r"); time.sleep(3); drain()
    cmd("echo LIVENESS_OK", settle=3.0)
    cmd("dmp BLK1 0 64", settle=5.0)          # firmware view of partition sector 0
    cmd("fs0:", settle=2.0)
    cmd("ls", settle=3.0)
    cmd("ls \\efi\\boot", settle=3.0)
    cmd("efibootdump", settle=4.0)            # if the shell app exists here
    print("### launching GRUB ###")
    cmd("\\efi\\boot\\bootx64.efi", settle=25.0)
    print("### tail of log after launch attempt ###")
    print(tail())
finally:
    s.close()
    subprocess.run(["taskkill", "-F", "-PID", str(proc.pid)], capture_output=True)
print("LOG: %s" % LOGF)
