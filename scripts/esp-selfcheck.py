#!/usr/bin/env python3
"""esp-selfcheck.py — walk the FAT32 written by esp-fixer.py from the INSIDE of the
written region (the way OVMF reads it: partition starts at region sector 0), and
compare against how the same walk looks if the BPB HiddSec is ignored.
Root cause check: does any part of the written tree resolve when read relative-to-region
vs relative-to-whole-disk?"""
import os, struct

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
IMG = os.path.join(ROOT, "output", "alpine-ram.img")
P1 = 2048

def walk(part_off_bytes):
    f = open(IMG, "rb")
    def rd(off, n):
        f.seek(part_off_bytes + off); return f.read(n)
    bpb = rd(0, 512)
    spc = bpb[13]; reserved = int.from_bytes(bpb[14:16], "little")
    fats = bpb[16]; spfat = int.from_bytes(bpb[36:40], "little")
    root_cl = int.from_bytes(bpb[44:48], "little")
    data = (reserved + fats * spfat)
    f1 = rd(reserved * 512, spfat * 512)
    def fat_next(cl):
        return int.from_bytes(f1[cl * 4: cl * 4 + 4], "little") & 0x0FFFFFFF
    def read_chain(cl):
        out = b""
        while cl < 0x0FFFFFF8:
            out += rd((data + (cl - 2) * spc) * 512, 512)
            cl = fat_next(cl)
        return out
    root = read_chain(root_cl)
    names = []
    for i in range(0, len(root), 32):
        e = root[i:i+32]
        if e[0] == 0: break
        if e[11] == 0x0F: continue
        nm = e[:11].decode(errors="replace").strip()
        names.append(nm)
    return bpb[82:90], names

# Interpretation A: partition-relative (correct; what OVMF does via Int13/BlockIo)
print("A region-relative:", walk(P1 * 512))
# Interpretation B: BPB_HiddSec absolute (what a reader that trusts HiddSec against the WHOLE disk does)
def walk_hidsec():
    f = open(IMG, "rb")
    f.seek(P1 * 512); bpb = f.read(512)
    hid = int.from_bytes(bpb[28:32], "little")
    reserved = int.from_bytes(bpb[14:16], "little")
    fats = bpb[16]; spfat = int.from_bytes(bpb[36:40], "little")
    # a reader trusting HiddSec vs whole-disk LBA0 looks at (hid + reserved + fats*spfat)
    f.seek((hid + reserved + fats * spfat) * 512)
    fat = f.read(spfat * 512)
    root_cl = int.from_bytes(bpb[44:48], "little")
    v = int.from_bytes(fat[root_cl * 4: root_cl * 4 + 4], "little") & 0x0FFFFFFF
    return f"root cluster FAT value under hidsec-trusting read: {v:#010x}"
print("B:", walk_hidsec())
