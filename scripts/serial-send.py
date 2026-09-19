#!/bin/bash
# Feed a string into QEMU's serial chardev (TCP 127.0.0.1:5555) using a
# short-lived Python client so bytes arrive as terminal keystrokes.
# Usage: python scripts/serial-send.py "fs0:" [more lines...]
import socket, sys, time, select

lines = sys.argv[1:]
s = socket.create_connection(("127.0.0.1", 5555), timeout=10)
s.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
for ln in lines:
    s.sendall((ln + "\r").encode())
    time.sleep(0.4)
# read back a little of what the console says right after
time.sleep(1.5)
out = b""
while True:
    r, _, _ = select.select([s], [], [], 1)
    if not r:
        break
    chunk = s.recv(65536)
    if not chunk:
        break
    out += chunk
s.close()
print(out.decode(errors="replace"))
