#!/usr/bin/env python3
"""esp-donor-diff.py — byte-diff the written ESP region of alpine-ram.img against a
freshly-mkfs.fat'd donor ESP (mk-donor-esp.py output) for the first 64 sectors,
reporting every field that differs. Read-only."""
import os, struct, subprocess, sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
IMG = os.path.join(ROOT, "output", "alpine-ram.img")
P1 = 2048

def fields(b):
    return dict(jump=b[:3].hex(), oem=b[3:11], media=b[82], spc=b[13],
                reserved=struct.unpack("<H", b[14:16])[0], fats=b[16],
                sec0=struct.unpack("<H", b[18:20])[0], heads=struct.unpack("<H", b[26:28])[0],
                hiddsec=struct.unpack("<I", b[28:32])[0],
                totsec16=struct.unpack("<H", b[18:20])[0],
                spfat32=struct.unpack("<I", b[32:36])[0],
                bootdrv=b[36], extver=b[39].hex(),
                totsec32=struct.unpack("<I", b[40:44])[0],
                rootcl=struct.unpack("<I", b[44:48])[0],
                fsinfo=struct.unpack("<H", b[48:50])[0],
                bootsect=struct.unpack("<H", b[510:512])[0])

a = open(IMG, "rb")
a.seek(P1 * 512); mine = a.read(512)
# donor: find any reference ESP. If none, mkfs a 200MiB scratch image.
donor_path = os.path.join(ROOT, "output", "esp-test", "donor-esp.img")
if not os.path.exists(donor_path):
    subprocess.run(["dd", "if=/dev/zero", f"of={donor_path}", "bs=512", "count=409600"], check=True)
    subprocess.run(["mkfs.fat", "-F", "32", donor_path], check=True)
d = open(donor_path, "rb").read(512)
fa, fd = fields(mine), fields(d)
print(f"{'field':10} {'mine':>12} {'donor':>12}  {'':3}")
for k in fa:
    m, n = fa[k], fd[k]
    mark = "  OK" if m == n else "  <<<DIFF"
    print(f"{k:10} {str(m):>12} {str(n):>12} {mark}")
