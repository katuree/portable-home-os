#!/usr/bin/env python3
"""fsinfo-check2.py — read FSInfo (sector 1) and the backup FSInfo (sector 7)
from esp-mkfs.img at their real byte offsets. bpb-check.py's offsets were
bugged (slice arithmetic), so re-verify before concluding anything."""
import struct

for name in (r"output\esp-mkfs.img", r"output\alpine-ram.img"):
    f = open(name, "rb")
    base = 2048*512 if "alpine" in name else 0
    f.seek(base + 512); fi = f.read(512)          # sector 1
    f.seek(base + 7*512); bf = f.read(512)        # sector 7 (bk+1)
    def show(tag, s):
        lead = struct.unpack("<I", s[0:4])[0]
        s2   = struct.unpack("<I", s[484:488])[0]
        free = struct.unpack("<I", s[488:492])[0]
        nfc  = struct.unpack("<I", s[492:496])[0]
        tr   = struct.unpack("<I", s[508:512])[0]
        print("%s %s: lead=%08x(need 41615252) struct2=%08x(need 41617272) free=%s nfc=%d trail=%08x(need AA550000)"
              % (name, tag, lead, s2,
                 "ERR" if s2 != 0x41617272 else free,
                 nfc, tr))
        return lead, s2, tr
    show("FSInfo(sector1):", fi)
    show("backup(sector7):", bf)
    f.close()
