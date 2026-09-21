#!/usr/bin/env python3
"""byte-check.py — read-only byte dump of MBR + p1 VBR/FSInfo from the image."""
import struct, sys, os

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
IMG = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "output", "alpine-ram.img")
P1 = 2048
f = open(IMG, "rb")

f.seek(0); mbr = f.read(512)
print(f"image: {IMG}")
print(f"size : {os.path.getsize(IMG)} bytes = {os.path.getsize(IMG)//512} sectors")
print("MBR sig:", mbr[510:512].hex())
for i in range(4):
    e = mbr[446+16*i:462+16*i]
    if e[4]:
        st, sz = struct.unpack("<I", e[8:12]), struct.unpack("<I", e[12:16])
        print(f"PTE{i}: boot={e[0]:#04x} type={e[4]:#04x} start={st[0]} size={sz[0]} end={st[0]+sz[0]-1}")

f.seek(P1*512); vbr = f.read(512)
print("\n-- VBR (sector 2048) --")
print("jump", vbr[0:3].hex(), "oem", vbr[3:11])
print("BytsPerSec", struct.unpack("<H", vbr[11:13])[0], "spc", vbr[13],
      "reserved", struct.unpack("<H", vbr[14:16])[0], "fats", vbr[16])
print("TotSec16", struct.unpack("<H", vbr[19:21])[0], "Media", hex(vbr[21]),
      "spfat", struct.unpack("<I", vbr[36:40])[0])
print("HiddSec", struct.unpack("<I", vbr[28:32])[0], "TotSec32", struct.unpack("<I", vbr[32:36])[0])
print("FSInfo", struct.unpack("<H", vbr[48:50])[0], "BkBoot", struct.unpack("<H", vbr[50:52])[0],
      "ExtSig", hex(vbr[66]), "VolID", vbr[67:71], "FSType", vbr[82:90])
print("VBR sig510:", vbr[510:512].hex())

f.seek((P1+1)*512); fi = f.read(512)
print("\n-- FSInfo (sector 2049) --")
print("sig1", struct.unpack("<I", fi[0:4])[0], "sig2", struct.unpack("<I", fi[488:492])[0],
      "free", struct.unpack("<I", fi[480:484])[0], "next", struct.unpack("<I", fi[484:488])[0],
      "sig510", fi[510:512].hex())

f.seek((P1+6)*512); bb = f.read(512)
print("\nBackup boot == VBR:", bb == vbr)

f.seek((P1+32)*512); fat = f.read(16)
print("FAT[0..3]:", [hex(x & 0x0FFFFFFF) for x in struct.unpack("<IIII", fat)])
