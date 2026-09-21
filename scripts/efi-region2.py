#!/usr/bin/env python3
"""efi-region2.py — full compare of BOOTX64.EFI on-disk vs donor; FAT chain walk."""
import hashlib, os, struct

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
f = open(os.path.join(ROOT, "output", "alpine-ram.img"), "rb")
donor = open(os.path.join(ROOT, "donor", "iso", "bootx64.efi"), "rb").read()
base = 2048 * 512
off = 0x418400
cl = (off - base - 6322 * 512) // 512 + 2
print("first cluster:", cl)

f.seek((2048 + 32) * 512)
fat = f.read(3151 * 512)
seen, cur, hops = set(), cl, 0
issue = None
while True:
    if cur in seen: issue = ("cycle", cur); break
    seen.add(cur)
    v = int.from_bytes(fat[cur * 4: cur * 4 + 4], "little") & 0x0FFFFFFF
    hops += 1
    if v >= 0x0FFFFFF8: break
    if v < 2: issue = ("bad", cur, hex(v)); break
    cur = v
    if hops > 2000: issue = ("long", hops); break
print("chain hops:", hops, "expected sectors:", (len(donor) + 511) // 512, "issue:", issue)

f.seek(off)
disk = f.read(len(donor))
same = disk == donor
print("full-file identical:", same)
if not same:
    diff = [i for i in range(0, len(donor)) if disk[i] != donor[i]]
    print("first diffs:", diff[:10], "count:", len(diff))
print("disk sha:", hashlib.sha256(disk).hexdigest()[:16], "donor sha:", hashlib.sha256(donor).hexdigest()[:16])
# what's in the sector right after the file (padding)?
f.seek(off + ((len(donor) + 511) // 512) * 512)
print("sector after file:", f.read(32).hex())
# PE header sanity of on-disk copy
pe = struct.unpack("<I", disk[0x3c:0x40])[0]
print("PE off", hex(pe), disk[pe:pe+4], "machine", hex(struct.unpack("<H", disk[pe+4:pe+6])[0]))
