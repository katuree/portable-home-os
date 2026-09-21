#!/usr/bin/env python3
"""efi-bootnext.py — drive OVMF via the serial-proxy to set BootNext=UEFI shell fallback
test: from the firmware Setup menu, navigate Boot Manager and try the removable media path.
Sends raw key sequences; logs everything to output/efi-bootnext.log."""
import sys, time, re
sys.path.insert(0, r"G:/Obsidian_Vaults/Mugen/Projects/portable-home-os/scripts")
import sp
ANSI = re.compile(r"\x1b\[[0-9;?]*[A-Za-z]|\x1b\][^\x07]*\x07")
def clean(s): return ANSI.sub("", s).replace("\r", "")

LOG = r"G:/Obsidian_Vaults/Mugen/Projects/portable-home-os/output/efi-bootnext.log"
def send(seq, t=4):
    r = sp.rpc({"cmd": seq, "t": t, "quiet": 1.0}, t + 20)
    out = clean(r.get("out", ""))
    return out

def snap():
    r = sp.rpc({"drain": {"t": 1, "quiet": 0.4}}, 30)
    return clean(r.get("out", ""))

log = []
def step(label, seq, t=4):
    o = send(seq, t)
    log.append(f"=== {label} {seq!r}\n{o}\n")
    open(LOG, "w").write("\n".join(log))
    return o

# probe: are we in Setup menu? send a no-op drain
log.append("=== initial\n" + snap())
open(LOG, "w").write("\n".join(log))
