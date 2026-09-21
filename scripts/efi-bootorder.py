#!/usr/bin/env python3
"""efi-bootorder.py — via OVMF Setup (serial), add a manual Boot#### entry for
FS0:\EFI\BOOT\BOOTX64.EFI and put it first, to see the firmware's load status/error.
Writes a readable transcript to output/efi-bootorder.log.
Key codes: ESC=\\x1b, Up=\\x1b[A, Down=\\x1b[B, Right=\\x1b[C, Left=\\x1b[D, Enter=\\r, Space=space.
"""
import re, sys, time
sys.path.insert(0, r"G:/Obsidian_Vaults/Mugen/Projects/portable-home-os/scripts")
import sp
ANSI = re.compile(r"\x1b\[[0-9;?]*[A-Za-z]|\x1b\][^\x07]*\x07")
LOG = r"G:/Obsidian_Vaults/Mugen/Projects/portable-home-os/output/efi-bootorder.log"
lines = []
def dump(): open(LOG, "w").write("\n\n".join(lines))
def clean(s): return ANSI.sub("", s).replace("\r", "")
def send(seq, t=3, label=""):
    r = sp.rpc({"cmd": seq, "t": t, "quiet": 1.0}, t + 25)
    o = clean(r.get("out", ""))
    lines.append(f"=== [{label}] sent={seq!r}\n{o[-800:]}")
    dump()
    return o

def main():
    plan = sys.argv[1] if len(sys.argv) > 1 else "probe"
    if plan == "probe":
        # Escape out of any open entry box back to top menu
        for _ in range(6):
            send("\x1b", 1, "esc")
            time.sleep(0.3)
        # one Down from language top -> Device Manager? capture what highlights
        send("\x1b[B", 2, "down")
    elif plan == "addentry":
        # from top menu: Down -> Boot Manager (assuming order lang,DM?,BM...)
        pass

if __name__ == "__main__":
    main()
