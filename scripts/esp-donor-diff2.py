#!/usr/bin/env python3
"""esp-donor-diff2.py — compare MY written ESP (alpine-ram.img @2048) against the
donor ISO's own ESP partition located by scanning the ISO for a FAT32 VBR, and
against the donor ESP extracted by mk-donor-esp.py if present. Field-level only."""
import os, struct

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
IMG = os.path.join(ROOT, "output", "alpine-ram.img")
ISO = os.path.join(ROOT, "donor", "alpine-standard-3.22.0-x86_64.iso")
P1 = 2048

def fields(b):
    if b[510:512] != b"\x55\xaa": return None
    return dict(media=hex(b[82]), spc=b[13], reserved=struct.unpack("<H", b[14:16])[0],
                fats=b[16], sec0=struct.unpack("<H", b[18:20])[0],
                heads=struct.unpack("<H", b[26:28])[0],
                hiddsec=struct.unpack("<I", b[28:32])[0],
                spfat32=struct.unpack("<I", b[32:36])[0],
                totsec32=struct.unpack("<I", b[40:44])[0],
                rootcl=struct.unpack("<I", b[44:48])[0],
                fsinfo=struct.unpack("<H", b[48:50])[0],
                backup=struct.unpack("<H", b[510:512])[0] and 0xAA55)

mine = fields(open(IMG, "rb").read(512, P1 * 512) if False else (lambda f: (f.seek(P1*512), f.read(512))[1])(open(IMG, "rb")))
print("mine:", mine)

# locate the ISO's ESP VBR: scan ISO for 'FAT32   ' at offset 82 with valid jump+sig
iso = open(ISO, "rb")
iso.seek(0, 2); isosize = iso.tell()
hits = []
step = 512
for off in range(0, min(isosize, 60 * 1024 * 1024), step):
    iso.seek(off); s = iso.read(512)
    if len(s) < 512: break
    if s[510:512] == b"\x55\xaa" and s[82:88] == b"FAT32   " and s[0] == 0xEB:
        hits.append(off)
        if len(hits) >= 6: break
print("ISO VBR candidates (byte offsets):", [h // 512 for h in hits])
for h in hits[:3]:
    iso.seek(h); print(f"  sector {h//512}:", fields(iso.read(512)))
