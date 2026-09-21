#!/usr/bin/env python3
"""esp-bootcheck.py — compare the BPB of the ESP carved out of alpine-ram.img (the one
that boots in QEMU) against the BPB written at LBA 2048 inside alpine-ram.img,
field by field, to catch a writer mismatch (wrong TotSec32 / spfat / hidden sectors /
media / fsinfo offset). Read-only."""
import os, struct

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
IMG = os.path.join(ROOT, "output", "alpine-ram.img")
P1 = 2048
BOOTING = os.path.join(ROOT, "output", "esp-test", "p1-only.img")

def f(b):
    g = lambda o, n=2: int.from_bytes(b[o:o+n], "little")
    return dict(jump=b[:3].hex(), oem=b[3:11], media=hex(b[82]), spc=b[13],
                reserved=g(14), fats=b[16], sec0=g(18), heads=g(26),
                hiddsec=g(28, 4), spfat32=g(32, 4), bootdrv=hex(b[36]),
                totsec32=g(40, 4), rootcl=g(44, 4), fsinfo=g(48), bootsect=g(510))

a = f((lambda h: (h.seek(P1 * 512), h.read(512))[1])(open(IMG, "rb")))
b = f(open(BOOTING, "rb").read(512))
keys = ["jump","oem","media","spc","reserved","fats","sec0","heads","hiddsec","spfat32","bootdrv","totsec32","rootcl","fsinfo","bootsect"]
print(f"{'field':9} {'in-disk@2048':>14} {'booting-copy':>14}")
for k in keys:
    m, n = str(a[k]), str(b[k])
    print(f"{k:9} {m:>14} {n:>14} {'' if m==n else '  <<< DIFF'}")
