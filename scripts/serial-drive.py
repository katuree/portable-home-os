#!/usr/bin/env python3
"""Drive QEMU's serial console interactively.
Connects to the TCP serial chardev (127.0.0.1:5555), reads a script file
(one command per line, blank lines ignored), sends each line as a keystroke
line and prints console output between steps.
Usage: python scripts/serial-drive.py script.txt [delay]
"""
import socket, sys, time, select

HOST, PORT = "127.0.0.1", 5555
script = sys.argv[1]
delay = float(sys.argv[2]) if len(sys.argv) > 2 else 1.5

s = socket.create_connection((HOST, PORT), timeout=15)
s.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)

def drain(wait=0.8, quiet_end=0.6):
    out = b""
    last = time.time()
    end = time.time() + wait
    while time.time() < end:
        r, _, _ = select.select([s], [], [], 0.2)
        if r:
            chunk = s.recv(65536)
            if chunk:
                out += chunk
                last = time.time()
        elif time.time() - last > quiet_end:
            break
    return out.decode(errors="replace")

# flush anything already buffered
drain(0.3, 0.2)

with open(script) as f:
    cmds = [ln.rstrip("\n") for ln in f if ln.strip()]

for c in cmds:
    tag = f"\n----- SEND: {c} -----\n"
    print(tag, end="")
    s.sendall((c + "\r").encode())
    print(drain(delay))
time.sleep(0.5)
rest = drain(1.0, 0.4)
if rest:
    print("----- TAIL -----\n" + rest)
s.close()
