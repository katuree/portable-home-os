#!/usr/bin/env python3
"""efiprobe.py — drive the EFI shell on the running QEMU (direct socket, no proxy).
Usage: python scripts/efiprobe.py "cmd1" "cmd2" ...   (output kept small)"""
import re, socket, sys, time
ANSI = re.compile(r"\x1b\[[0-9;?]*[A-Za-z]|\x1b\][^\x07]*\x07")
def clean(s): return ANSI.sub("", s).replace("\r", "")
port = int(sys.argv[1]) if sys.argv[1].isdigit() else 5555
args = sys.argv[2:] if sys.argv[1].isdigit() else sys.argv[1:]
s = socket.create_connection(("127.0.0.1", port), timeout=10)
def read(t=3):
    s.settimeout(t); out = b""
    try:
        while True:
            c = s.recv(4096)
            if not c: break
            out += c
    except socket.timeout:
        pass
    return out.decode(errors="replace")
read(1)
out_all = []
for c in args:
    s.sendall((c + "\r").encode()); time.sleep(2.0)
    o = clean(read(5))
    out_all.append(f">>> {c}\n{o[-900:]}")
print("\n".join(out_all))
