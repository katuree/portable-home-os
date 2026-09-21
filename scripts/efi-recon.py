#!/usr/bin/env python3
"""efi-recon.py — via EFI shell on port 5555 (p1-only VM): map the disk, confirm
BOOTX64.EFI loads, then create an fs0:\EFI\BOOT\BOOTX64.NSH that chains to it,
so a cold reboot tests OVMF's removable fallback end-to-end.
Key insight: the p1-only super-floppy IS bootable by OVMF — use it to isolate
whether BOOTX64.EFI itself (grub/shim) is healthy, before blaming the MBR."""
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
    s.sendall((c + "\r").encode()); time.sleep(1.2)
    return read(t)
read(1)
for c in ["fs0:", "cd \\", "mkdir \\EFI\\OSPT", "ls \\EFI"]:
    print("===", c, "=>", send(c)[-300:])
PYEOF_MARK = None
