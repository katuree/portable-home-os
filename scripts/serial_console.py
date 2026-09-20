"""serial_console.py - raw serial interaction with the HOMEOS VM (port 5555).

Usage:
  python serial_console.py              # attach, dump recent, stay attached (Ctrl-C to stop; VM keeps running)
  python serial_console.py --send "cmd" # connect, send a line, wait, print tail
  python serial_console.py --tail N     # just dump last N KB of the logfile
"""
import socket, sys, time, os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LOG = os.path.join(ROOT, "output", "bootclean-pc.log")

def connect(timeout=60):
    last = None
    for _ in range(timeout):
        try:
            s = socket.create_connection(("127.0.0.1", 5555), timeout=8)
            return s
        except OSError as e:
            last = e
            time.sleep(1)
    raise last

def recv_all(s, secs, quiet_exit=False):
    s.settimeout(1.0)
    buf = b""
    end = time.time() + secs
    while time.time() < end:
        try:
            d = s.recv(65536)
            if d:
                buf += d
            else:
                if quiet_exit: break
        except socket.timeout:
            pass
    return buf.decode("utf-8", "replace").replace("\r", "")

def tail_log(n=6000):
    try:
        with open(LOG, "rb") as f:
            f.seek(0, 2)
            sz = f.tell()
            f.seek(max(0, sz - n))
            return f.read().decode("utf-8", "replace").replace("\r", "")
    except FileNotFoundError:
        return "(no log)"

def send(s, line, wait=2):
    s.sendall((line + "\r").encode())
    time.sleep(wait)

if __name__ == "__main__":
    args = sys.argv[1:]
    if args and args[0] == "--tail":
        print(tail_log(int(args[1]) if len(args) > 1 else 6000))
        sys.exit(0)
    s = connect()
    if args and args[0] == "--send":
        print(recv_all(s, 1))
        send(s, args[1], wait=int(args[2]) if len(args) > 2 else 3)
        print(recv_all(s, 5))
    else:
        print(recv_all(s, 10))
    s.close()