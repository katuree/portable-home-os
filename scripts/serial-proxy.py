#!/usr/bin/env python3
"""serial-proxy.py — persistent owner of QEMU's TCP serial chardev.

QEMU 11 on Windows wedges its socket chardev (server=on,wait=off) after an
unclean client close: netstat shows LISTENING but new connects get
WinError 10061, and chardev-change can't re-point socket backends. So NO
harness script may touch port 5555 while the proxy runs.

Design:
  - ONE process connects to QEMU serial (127.0.0.1:5555) right after QEMU
    starts and holds that connection for the VM's whole life.
  - Streams everything into a rolling log file (serial-proxy.log).
  - Exposes a local control pipe (newline-delimited JSON over
    127.0.0.1:5556) for harness scripts: send commands, drain output.

Protocol (one JSON object per line on port 5556):
  {"cmd": "..."}                  -> sends the string + CR to the guest
  {"drain": {"t": 5, "quiet": 0.5}} -> returns buffered output since last drain
  {"read": true}                  -> returns all output buffered so far
  {"ping": true}                  -> {"ok": true, "qemu": "up|down", "bytes": N}
Responses come back as a single JSON line {"ok":..., "out":...}.

Usage:
  python scripts/serial-proxy.py            # start (detached by caller)
  python scripts/serial-proxy.py --status   # ping the running proxy
"""
import json, os, select, socket, sys, threading, time

QPORT = 5555
CPORT = 5556
HERE = os.path.dirname(os.path.abspath(__file__))
LOGFILE = os.path.join(HERE, "..", "output", "serial-proxy.log")

lock = threading.Lock()
buf = bytearray()          # all bytes seen from QEMU since start
dead = False               # True if we lost the QEMU connection
client_sock_holder = []

def reader(s):
    global dead
    try:
        while True:
            try:
                data = s.recv(65536)
            except socket.timeout:
                continue          # idle serial is NORMAL; never kill the reader
            if not data:
                break
            with lock:
                buf.extend(data)
            try:
                with open(LOGFILE, "ab") as f:
                    f.write(data)
            except OSError:
                pass
    finally:
        dead = True
        print("[proxy] qemu serial connection closed (reader EOF)", flush=True)

def get_bytes_since(marker: int) -> bytes:
    with lock:
        return bytes(buf[marker:])

def drain(timeout: float, quiet: float) -> tuple:
    """Wait up to timeout, return (text, new_marker) settling after `quiet` idle."""
    start = len(buf)
    last_change = time.time()
    end = time.time() + timeout
    while time.time() < end:
        time.sleep(0.1)
        cur = len(buf)
        if cur != start_last[0]:
            start_last[0] = cur
            last_change = time.time()
        elif time.time() - last_change > quiet:
            break
        if time.time() - last_change > quiet and time.time() > end:
            break
    txt = get_bytes_since(start).decode(errors="replace")
    return txt, len(buf)
start_last = [0]

def handle(c):
    global dead
    c.settimeout(600)
    data = b""
    while True:
        try:
            chunk = c.recv(65536)
        except Exception:
            break
        if not chunk:
            break
        data += chunk
        while b"\n" in data:
            line, data = data.split(b"\n", 1)
            if not line.strip():
                continue
            resp = {"ok": True}
            try:
                req = json.loads(line.decode(errors="replace"))
            except Exception as e:
                resp = {"ok": False, "err": f"bad json: {e}"}
                c.sendall(json.dumps(resp).encode() + b"\n")
                continue
            if "ping" in req:
                resp.update({"qemu": "down" if dead else "up", "bytes": len(buf)})
            elif "read" in req:
                resp["out"] = bytes(buf).decode(errors="replace")
            elif "drain" in req:
                d = req["drain"] if isinstance(req["drain"], dict) else {}
                txt, _ = drain(float(d.get("t", 5)), float(d.get("quiet", 0.5)))
                resp["out"] = txt
            elif "cmd" in req:
                start_marker = len(buf)
                try:
                    qsock = client_sock_holder[0]
                    qsock.sendall((req["cmd"] + "\r").encode())
                except Exception as e:
                    resp = {"ok": False, "err": f"qemu send failed: {e}"}
                else:
                    time.sleep(0.2)
                    t = float(req.get("t", 6)); quiet = float(req.get("quiet", 0.5))
                    end = time.time() + t
                    last = start_marker; last_change = time.time()
                    while time.time() < end:
                        time.sleep(0.1)
                        cur = len(buf)
                        if cur != last:
                            last = cur; last_change = time.time()
                        elif time.time() - last_change > quiet:
                            break
                    resp["out"] = get_bytes_since(start_marker).decode(errors="replace")
            c.sendall(json.dumps(resp).encode() + b"\n")
    try:
        c.close()
    except Exception:
        pass

def main():
    if "--status" in sys.argv:
        try:
            s = socket.create_connection(("127.0.0.1", CPORT), timeout=3)
            s.sendall(b'{"ping":true}\n')
            print(s.recv(65536).decode())
        except Exception as e:
            print("proxy down:", e)
        return

    # connect to QEMU serial and HOLD it
    print(f"[proxy] connecting to qemu serial 127.0.0.1:{QPORT} ...", flush=True)
    qs = None
    while qs is None:
        try:
            qs = socket.create_connection(("127.0.0.1", QPORT), timeout=10)
            qs.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        except Exception as e:
            print(f"[proxy] qemu serial not up yet ({e}); retry in 2s", flush=True)
            time.sleep(2)
    client_sock_holder.append(qs)
    threading.Thread(target=reader, args=(qs,), daemon=True).start()
    print("[proxy] holding qemu serial connection", flush=True)

    srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    srv.bind(("127.0.0.1", CPORT))
    srv.listen(8)
    print(f"[proxy] control API on 127.0.0.1:{CPORT}", flush=True)
    while True:
        try:
            c, _ = srv.accept()
            threading.Thread(target=handle, args=(c,), daemon=True).start()
        except Exception:
            time.sleep(1)

if __name__ == "__main__":
    main()
