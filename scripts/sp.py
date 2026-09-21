#!/usr/bin/env python3
"""sp.py — harness client for serial-proxy (port 5556). Usage:
  python scripts/sp.py ping
  python scripts/sp.py cmd "cat /run/homeos/state" [t]
  python scripts/sp.py read
"""
import json, socket, sys

def rpc(obj, t=600):
    s = socket.create_connection(("127.0.0.1", 5556), timeout=t)
    s.sendall((json.dumps(obj) + "\n").encode())
    data = b""
    while True:
        try:
            c = s.recv(65536)
        except Exception:
            break
        if not c:
            break
        data += c
        if b"\n" in data:
            break
    s.close()
    return json.loads(data.decode(errors="replace").split("\n")[0])

def cmd(text, t=8.0, quiet=0.5):
    r = rpc({"cmd": text, "t": t, "quiet": quiet}, t=t + 10)
    return r.get("out", r if isinstance(r, str) else "")

if __name__ == "__main__":
    a = sys.argv[1:]
    if not a:
        print(__doc__); sys.exit(2)
    if a[0] == "ping":
        print(rpc({"ping": True}))
    elif a[0] == "read":
        r = rpc({"read": True}, t=60)
        print(r.get("out", "")[-int(a[1]) if len(a) > 1 else 8000:])
    elif a[0] == "cmd":
        t = float(a[2]) if len(a) > 2 else 8.0
        r = rpc({"cmd": a[1], "t": t, "quiet": 0.5})
        print(r.get("out", r))
