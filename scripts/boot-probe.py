#!/usr/bin/env python3
"""boot-probe.py — q35+UEFI, dual serial: file sink (evidence) + socket
(interactive EFI shell, sole client). Type 8.3-safe commands, verify via the
file sink. BOOTX64 is placed at /EFI/ on the ESP so the default removable
path \EFI\BOOT\BOOTX64.EFI is NOT what loads; we launch it manually and
capture GRUB's diagnostics."""
import os, subprocess, socket, sys, time, shutil

ROOT = r"G:\Obsidian_Vaults\Mugen\Projects\portable-home-os"
sys.path.insert(0, os.path.join(ROOT, "scripts"))
import esp_guard
Q = r"C:\Program files\qemu\qemu-system-x86_64.exe"
CODE = r"C:\Program files\qemu\share\edk2-x86_64-code.fd"
VARSF = os.path.join(ROOT, "boot", "efivars", "ovsec-probe.fd")
DISK = os.path.join(ROOT, "output", "alpine-ram.img")
LOGF = os.path.join(ROOT, "output", "fs-q35-uefi.log")

# refuse to boot a stale/corrupted p1 (see esp_guard.py; written by mk_esp.py)
esp_guard.require(DISK, 2048, 327680)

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
        "-chardev", "socket,id=s1,host=127.0.0.1,port=5557,server=on,wait=off",
        "-serial", "chardev:s1",
        "-monitor", "tcp:127.0.0.1:8888,server,nowait",
        "-display", "none"]
proc = subprocess.Popen(args)
print("qemu pid", proc.pid)

def wait_shell(timeout=180):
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

s = socket.create_connection(("127.0.0.1", 5557), timeout=10)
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
    if sock.strip(): print("sock:", sock[-600:])
    if delta.strip(): print("file:", delta[-600:])

try:
    drain()
    for c in ["connect -r", "map -r", "fs0:", "ls", "cd efi", "ls", "cd boot", "ls", "cd ..", "ls", "map -r"]:
        cmd(c)
    time.sleep(20)
    print("=== final file tail ===")
    with open(LOGF, errors="replace") as f:
        f.seek(max(0, os.path.getsize(LOGF) - 2500))
        print(f.read())
finally:
    s.close()
    subprocess.run(["taskkill", "-F", "-PID", str(proc.pid)], capture_output=True)
