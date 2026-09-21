#!/usr/bin/env python3
"""drive-efi.py — send commands to the running EFI shell via proxy, print clean output."""
import sys, re, time
sys.path.insert(0, r"G:/Obsidian_Vaults/Mugen/Projects/portable-home-os/scripts")
import sp
ANSI = re.compile(r"\x1b\[[0-9;?]*[A-Za-z]|\x1b\][^\x07]*\x07")
def clean(s): return ANSI.sub("", s).replace("\r","")
def send(c, t=8):
    r = sp.rpc({"cmd":c,"t":t,"quiet":1.5}, t+15)
    return clean(r.get("out",""))
cmds = sys.argv[1:]
for c in cmds:
    print(f">>> {c}")
    print(send(c))
