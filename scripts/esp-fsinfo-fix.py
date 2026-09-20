#!/usr/bin/env python3
"""fsck-lite for alpine-ram.img p1 ESP: fix FSInfo sector signatures in place."""
import os, struct
ROOT=os.path.abspath(os.path.join(os.path.dirname(__file__),".."))
IMG=os.path.join(ROOT,"output","alpine-ram.img")
P1=2048*512
with open(IMG,"r+b") as f:
    f.seek(P1); bpb=f.read(512)
    reserved=int.from_bytes(bpb[14:16],"little"); fsinfo=int.from_bytes(bpb[48:50],"little")
    bk=int.from_bytes(bpb[50:52],"little")
    fi=bytearray(f.read(512))
    print("before: lead=",fi[:4].hex(),"struct488=",fi[488:492].hex(),"trail510=",fi[510:512].hex())
    fi[0:4]=struct.pack("<I",0x41615252)
    fi[488:492]=struct.pack("<I",0x61417272)
    fi[480:484]=struct.pack("<I", 51085)   # free clusters hint
    fi[484:488]=struct.pack("<I", 2)
    fi[510:512]=b"\x55\xAA"
    f.seek(P1+fsinfo*512); f.write(fi)
    # backup FSInfo (right after backup boot sector)
    f.seek(P1+bk*512+512); f.write(fi)
    f.flush(); os.fsync(f.fileno())
    f.seek(P1+fsinfo*512); chk=f.read(512)
    print("after: lead=",chk[:4].hex(),"struct488=",chk[488:492].hex())
print("FSINFO_FIXED")
