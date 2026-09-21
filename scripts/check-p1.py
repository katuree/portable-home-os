#!/usr/bin/env python3
import struct
f=open(r"G:/Obsidian_Vaults/Mugen/Projects/portable-home-os/output/alpine-ram.img","rb")
f.seek(446); e=f.read(16)
print('p1 type: 0x%02X' % e[4])
f.seek(2048*512); b=f.read(512)
print('HiddSec:', int.from_bytes(b[28:32],'little'))
print('TotSec32:', int.from_bytes(b[32:36],'little'))
