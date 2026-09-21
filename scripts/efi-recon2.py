#!/usr/bin/env python3
"""efi-recon2.py — decisive: map fs0, copy BOOTX64.EFI to fs0:\startup.nsh? No —
write fs0:\startup.nsh that runs \EFI\BOOT\BOOTX64.EFI. Then cold-reboot: if the
shell auto-runs startup.nsh and grub appears, the whole chain except OVMF's
removable-boot is proven. Keep output small via file redirect."""
import re, socket, time
ANSI = re.compile(r"\x1b\[[0-9;?]*[A-Za-z]|\x1b\][^\x07]*\x07")
def clean(s): return ANSI.sub("", s).replace("\r", "")
s = socket.create_connection(("127.0.0.1", 5555), timeout=10)
def read(t=6):
    s.settimeout(t); out = b""
    try:
        while True:
            c = s.recv(4096)
            if not c: break
            out += c
    except socket.timeout:
        pass
    return clean(out.decode(errors="replace"))
def send(c, t=6):
    s.sendall((c + "\r").encode()); time.sleep(1.5)
    return read(t)
read(1)
for c in ["fs0:", "cd \\", "echo \\EFI\\BOOT\\BOOTX64.EFI > startup.nsh", "type startup.nsh"]:
    print("===", c, "=>", send(c)[-250:])
