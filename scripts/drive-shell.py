#!/usr/bin/env python3
"""drive-shell.py — drive the EFI shell via the QEMU human monitor with a
FRESH telnet-less connection per command and sendinput (HMP 8+; takes a
quoted string), verifying the effect by reading back the serial log file.
If sendinput is unsupported, fall back to per-char sendkey (raw evdev
keycodes via a small table for a-z, 0-9, space, colon, slash, dot, enter)."""
import socket, sys, time, os

MON = ("127.0.0.1", 8888)

def hmp(cmd, wait=1.5):
    s = socket.create_connection(MON, timeout=10)
    s.settimeout(wait)
    buf = ""
    try:
        s.sendall(f"{cmd}\r".encode())
        t0 = time.time()
        while time.time() - t0 < wait:
            try: d = s.recv(65536)
            except socket.timeout: break
            if not d: break
            buf += d.decode(errors="replace")
    finally:
        s.close()
    return buf

KEYMAP = {c: str(i) for i, c in enumerate("1234567890")}          # evdev 2..11
for i, c in enumerate("qwertyuiop"): KEYMAP[c] = str(16 + i)
for i, c in enumerate("asdfghjkl"):  KEYMAP[c] = str(30 + i)
for i, c in enumerate("zxcvbnm"):    KEYMAP[c] = str(44 + i)
KEYMAP.update({"/": "53", ":": "39", ".": "83", "-": "12", "\r": "28", " ": "57"})

def type_sendkey(text):
    for ch in text.lower():
        k = KEYMAP.get(ch)
        if k: hmp(f"sendkey {k}", wait=0.15)
    hmp("sendkey enter", wait=1.5)

def run(logpath, commands):
    def logsize(): return os.path.getsize(logpath) if os.path.exists(logpath) else 0
    for c in commands:
        print(f">> {c}")
        before = logsize()
        r = hmp(f'sendinput "{c}"', wait=1.0)
        if "unknown" in r.lower() or "invalid" in r.lower() or "ambiguous" in r.lower():
            print("   sendinput rejected -> sendkey fallback")
            type_sendkey(c)
        time.sleep(2)
        with open(logpath, errors="replace") as f:
            f.seek(before)
            new = f.read()
        print("   log delta:", repr(new[-400:]) if new.strip() else "(nothing)")

if __name__ == "__main__":
    log = os.environ.get("SERIAL_LOG", r"G:\Obsidian_Vaults\Mugen\Projects\portable-home-os\output\fs-q35-uefi.log")
    run(log, sys.argv[1:] or ["fs0:", "ls", "EFI/BOOT/BOOTX64.EFI"])
