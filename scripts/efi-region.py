#!/usr/bin/env python3
"""efi-region.py — locate BOOTX64.EFI content on-disk in p1; report MZ hits,
last-cluster padding, and compare against donor/iso/bootx64.efi."""
import hashlib, os, struct, sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
f = open(os.path.join(ROOT, "output", "alpine-ram.img"), "rb")
P1 = 2048
# from byte-check: reserved=32 spfat=3151 fats=2 -> data_start=6322 ; cluster2 first sector
region_start = (P1 + 6322) * 512
f.seek(region_start)
buf = f.read(1 << 20)  # 1 MiB past data start
mz = []
pos = 0
while True:
    i = buf.find(b"MZ", pos)
    if i < 0 or i > len(buf) - 2: break
    mz.append(region_start + i)
    pos = i + 1
print("MZ hits (abs byte offsets):", [hex(x) for x in mz[:10]], "count", len(mz))

donor = open(os.path.join(ROOT, "donor", "iso", "bootx64.efi"), "rb").read()
print("donor len", len(donor), "sha", hashlib.sha256(donor).hexdigest()[:16])

for off in mz:
    f.seek(off)
    d = f.read(len(donor))
    if d[:2] == b"MZ":
        f.seek(off); head = f.read(4096)
        # check tail of last cluster: EFI spans ceil(847872/512)=1656 clusters? spc=1 -> 1656 sectors
        sectors = (len(donor) + 511)//512
        f.seek(off + sectors*512 - 512)
        tail = f.read(512)
        print(f"MZ@{hex(off)}: first4k==donor {head[:4096]==donor[:4096]}, "
              f"last-sector all-zero {tail.count(0)==512}, "
              f"tail[:16] {tail[:16].hex()}")
