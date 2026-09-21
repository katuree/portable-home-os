#!/usr/bin/env python3
"""drive2.py — EFI-shell driver with output captured to a file (keeps terminal small)."""
import sys, re
sys.path.insert(0, r"G:/Obsidian_Vaults/Mugen/Projects/portable-home-os/scripts")
import sp
ANSI = re.compile(r"\x1b\[[0-9;?]*[A-Za-z]|\x1b\][^\x07]*\x07")
def clean(s): return ANSI.sub("", s).replace("\r","")
def send(c, t=12):
    r = sp.rpc({"cmd":c,"t":t,"quiet":1.5}, t+25)
    return clean(r.get("out",""))
out_file = r"G:/Obsidian_Vaults/Mugen/Projects/portable-home-os/output/drive2.log"
text = []
for c in sys.argv[1:]:
    o = send(c)
    text.append(f">>> {c}\n{o}")
blob = "\n".join(text)
open(out_file, "w").write(blob)
print(f"wrote {len(blob)} chars to {out_file}")
print(blob[-2000:])
