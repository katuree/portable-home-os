#!/usr/bin/env python3
"""esp-fsinfo-check.py — locate where spfat=409600 lands in the written ESP and
whether FSInfo/backup-boot sectors are clobbered — the collision the user said was
fixed. Compare esp-fixer.py's *intended* layout (reserved=32, spfat=1598) with the
*actual bytes on disk*."""
import struct
f = open("output/alpine-ram.img", "rb")
P1 = 2048
f.seek(P1 * 512); bpb = f.read(512)
g = lambda b, o, n=2: int.from_bytes(b[o:o+n], "little")
print("ON-DISK BPB: spfat32 =", g(bpb,32,4), " reserved =", g(bpb,14), " fsinfo =", g(bpb,48))
# intended
spfat = 1598
clusters = (409600 - 32 - 2*spfat)//1
need = -(-(clusters+2)*4 // 512)
print(f"INTENDED: clusters={clusters} spfat={spfat} (recomputed need={need})")
# check FSInfo sector @P1+1
f.seek(P1*512 + 512); fi = f.read(512)
print("FSInfo@1: lead", hex(g(fi,0,4)), "struct@484", hex(g(fi,484,4)),
      "free@488", g(fi,488,4), "trail@508", hex(g(fi,508,4)))
# backup VBR @P1+6
f.seek(P1*512 + 6*512); bk = f.read(512)
same = bpb[:11] == bk[:11] and bpb[36:44] == bk[36:44] and bpb[510:512] == bk[510:512]
print("backup VBR@6 looks like a copy:", same, bk[:3].hex(), bk[510:512].hex())
# where does FAT1 actually start on disk? check sector 32 and sector 1598*1+... 
for off in (32, 33, 34, 36):
    f.seek(P1*512 + off*512); s = f.read(64)
    print(f"sector+{off} first bytes:", s[:24].hex())
