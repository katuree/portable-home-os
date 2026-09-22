#!/usr/bin/env python3
"""bcd-boot.py — decisive: does OVMF's own FAT *driver* (BCD loader) see the
ESP files? The shell's FS0 is a different code path than the Boot#### loader.
BootManagerMenuApp (UIApp) may not exist in this -vars.fd; use `exit` from the
shell instead: BdsBoot falls through and the loader re-runs, and its error
strings ("Volume Bootable", "Start Options", file-not-found paths) print to
serial. Also probe 'bcfg' presence (real one prints BootCurrent/Boot####)."""
import os, subprocess, socket, sys, time, shutil

ROOT = r"G:\Obsidian_Vaults\Mugen\Projects\portable-home-os"
sys.path.insert(0, os.path.join(ROOT, "scripts"))
import esp_guard

Q = r"C:\Program files\qemu\qemu-system-x86_64.exe"
CODE = r"C:\Program files\qemu\share\edk2-x86_64-code.fd"
VARSF = os.path.join(ROOT, "boot", "efivars", "ovsec-bcd.fd")
DISK = os.path.join(ROOT, "output", "alpine-ram.img")
LOGF = os.path.join(ROOT, "output", "bcd-boot.log")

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
        "-chardev", "socket,id=s1,host=127.0.0.1,port=5562,server=on,wait=off",
        "-serial", "chardev:s1",
        "-monitor", "tcp:127.0.0.1:8893,server,nowait",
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

s = socket.create_connection(("127.0.0.1", 5562), timeout=10)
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
    s.sendall(b"\r"); time.sleep(3); drain()
    # exit the shell: BdsBoot resumes -> disk BootNext/fallback loader output
    s.sendall(b"exit\r")
    time.sleep(30)
finally:
    s.close()
    subprocess.run(["taskkill", "-F", "-PID", str(proc.pid)], capture_output=True)

with open(LOGF, errors="replace") as f:
    log = f.read()
print("LOG chars:", len(log))
key = ("Volume Bootable", "Start Options", "Boot0000", "Boot0001", "Boot0002",
       "removable", "BOOTX64", "Fallback", "BSF", "matched", "not found",
       "Aborted", "Unsupported", "Security Violation", "Access Denied", "MDLoad")
for line in log.splitlines():
    if any(k.lower() in line.lower() for k in key):
        print("|", line.strip()[:220])
print("LOG:", LOGF)
