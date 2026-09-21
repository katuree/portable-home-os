#!/usr/bin/env python3
"""esp-donor-diff3.py — byte-compare my written ESP VBR against the donor Alpine ISO's
own ESP VBR (found by scanning the ISO for a FAT32 VBR), field by field, including
exact byte offsets of any diff. Also compares the boot-sector bootstrap region
(bytes 0..511) sector-wide for the first differing offset."""
import os, struct
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
IMG = os.path.join(ROOT, "output", "alpine-ram.img")
P1 = 2048
ISO = None
for cand in [os.path.join(ROOT,"donor","alpine-standard-3.22.0-x86_64.iso"),
             os.path.join(ROOT,"donor","alpine-standard-3.22.0-x86_64.iso")]:
    if os.path.exists(cand): ISO = cand; break
if not ISO:
    import glob
    hits = glob.glob(os.path.join(ROOT, "donor", "*.iso"))
    ISO = hits[0] if hits else None
print("ISO:", ISO)
mine = (lambda h: (h.seek(P1*512), h.read(512))[1])(open(IMG,"rb"))
iso = open(ISO,"rb"); iso.seek(0,2); n=iso.tell()
iso.seek(0)
# Alpine ISOs embed an isohybrid MBR; the ESP is usually at LBA 0? No — scan for FAT32 VBR.
cands=[]
for off in range(0, min(n, 80*1024*1024), 512):
    iso.seek(off); s=iso.read(512)
    if s[510:512]==b"\x55\xaa" and s[82:88]==b"FAT32   " and s[0]==0xEB:
        cands.append(off)
print("donor ESP VBR candidates (LBA):", [c//512 for c in cands[:8]])
if cands:
    iso.seek(cands[0]); donor=iso.read(512)
    g=lambda b,o,n=2: int.from_bytes(b[o:o+n],"little")
    names=[("media",82,1),("spc",13,1),("reserved",14,2),("fats",16,1),
           ("sec0",18,2),("heads",26,2),("hiddsec",28,4),("spfat32",32,4),
           ("bootdrv",36,1),("totsec32",40,4),("rootcl",44,4),("fsinfo",48,2),("bkboot",510,2) if False else ("sig",510,2)]
    for nm,o,l in names:
        mv,dv=(mine[o:o+l], donor[o:o+l])
        print(f"{nm:9} mine={int.from_bytes(mv,'little'):>12} donor={int.from_bytes(dv,'little'):>12} {'' if mv==dv else '<<< DIFF'}")
    first=next((i for i in range(512) if mine[i]!=donor[i]), None)
    print("first differing byte offset:", first, "mine" if first is None else f"mine={mine[first]:#x} donor={donor[first]:#x}")
