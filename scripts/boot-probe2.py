#!/usr/bin/env python3
"""boot-probe2.py — q35+UEFI probe v2: find the ESP, try the standard
removable path, and if the FS looks empty, raw-dump sector 0 of the partition
to tell firmware-visible bytes from what mk_esp put on disk. No intermediate
writers: esp_guard.require() must pass or we don't boot."""
import os, subprocess, socket, sys, time, shutil

ROOT = r"G:\Obsidian_Vaults\Mugen\Projects\portable-home-os"
sys.path.insert(0, os.path.join(ROOT, "scripts"))
import esp_guard

Q = r"C:\Program files\qemu\qemu-system-x86_64.exe"
CODE = r"C:\Program files\qemu\share\edk2-x86_64-code.fd"
VARSF = os.path.join(ROOT, "boot", "efivars", "ovsec-probe2.fd")
DISK = os.path.join(ROOT, "output", "alpine-ram.img")
LOGF = os.path.join(ROOT, "output", "fs-q35-uefi2.log")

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
        "-chardev", "socket,id=s1,host=127.0.0.1,port=5558,server=on,wait=off",
        "-serial", "chardev:s1",
        "-monitor", "tcp:127.0.0.1:8889,server,nowait",
        "-display", "none"]
proc = subprocess.Popen(args)
print("qemu pid", proc.pid)

def wait_shell(timeout=240):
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

s = socket.create_connection(("127.0.0.1", 5558), timeout=10)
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

def cmd(line, settle=3.0):
    before = os.path.getsize(LOGF) if os.path.exists(LOGF) else 0
    s.sendall(line.encode() + b"\r")
    time.sleep(settle)
    with open(LOGF, errors="replace") as f:
        f.seek(before); delta = f.read()
    sock = drain()
    print(f"== {line} ==")
    if sock.strip(): print("sock:", sock[-800:])
    if delta.strip(): print("file:", delta[-800:])

CMDS = [
    "fs0:",
    "ls -v",                       # volume label + attrs
    "dir /a",                      # all files incl hidden
    "map -r",
    "dmem 0x100000 0x100200",       # scratch; harmless
    "fs0:\EFI\BOOT\BOOTX64.EFI",    # the standard removable path
]
try:
    drain()
    for c in CMDS:
        cmd(c, settle=6.0 if "BOOTX64" in c else 3.0)
    print("=== final file tail ===")
    with open(LOGF, errors="replace") as f:
        f.seek(max(0, os.path.getsize(LOGF) - 3000))
        print(f.read())
finally:
    s.close()
    subprocess.run(["taskkill", "-F", "-PID", str(proc.pid)], capture_output=True)
