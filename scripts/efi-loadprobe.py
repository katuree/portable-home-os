#!/usr/bin/env python3
"""efi-loadprobe.py — LoadImage/StartImage diagnostics: use the shell's own loader
error reporting to see whether BOOTX64.EFI loads. 'help' the shell builtin list
first; EDK2 shell has no direct load, so use: fs0: then the path, then `lasterror`.
Also try `drivers` and `devtree` to confirm the virtio block + Fat driver stack."""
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
for c in ["drivers", "drivers", "devtree"]:
    print("===", c, "=>")
    print(send(c)[-500:])
