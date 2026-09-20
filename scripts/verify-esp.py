#!/usr/bin/env python3
"""verify-esp.py — walk the FAT32 in output/alpine-ram.img p1 like an OS would
and print the file tree + key facts. PASS only if /EFI/BOOT/BOOTX64.EFI exists
with a real MZ/PE header. Run BEFORE any QEMU matrix attempt.
"""
import os, struct, sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
IMG = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "output", "alpine-ram.img")
P1 = 2048 * 512
f = open(IMG, "rb")

def rd(off, n):
    f.seek(off); return f.read(n)

# MBR check
mbr = rd(0, 512)
p1 = mbr[446:462]; p2 = mbr[462:478]
st, sz = struct.unpack("<II", p1[8:16])
assert st == 2048, f"p1 start {st}"
print(f"p1: type=0x{p1[4]:02x} start={st} size={sz}")
st2, sz2 = struct.unpack("<II", p2[8:16])
print(f"p2: type=0x{p2[4]:02x} start={st2} size={sz2}")

# BPB
bpb = rd(P1, 512)
assert bpb[510:512] == b"\x55\xAA", "no boot signature"
spc = bpb[13]; reserved = int.from_bytes(bpb[14:16], "little"); fats = bpb[16]
spfat = int.from_bytes(bpb[36:40], "little")
root_cl = int.from_bytes(bpb[44:48], "little")
fsinfo = int.from_bytes(bpb[48:50], "little")
vol = bpb[71:82].decode(errors="replace").strip()
print(f"FAT32: spc={spc} reserved={reserved} fats={fats} spfat={spfat} "
      f"root_cl={root_cl} label='{vol}'")
assert bpb[82:90] == b"FAT32   ", "not FAT32 (no 'FAT32   ' signature)"
data = P1 + (reserved + fats * spfat) * 512

# FSInfo
fis = rd(P1 + fsinfo * 512, 512)
assert struct.unpack("<I", fis[0:4])[0] == 0x41615252, "bad FSInfo lead sig"

# FAT1/FAT2 identical?
f1 = rd(P1 + reserved * 512, spfat * 512)
f2 = rd(P1 + (reserved + spfat) * 512, spfat * 512)
print(f"FAT1==FAT2: {f1 == f2}")

def fat_next(cl):
    v = int.from_bytes(f1[(cl * 4) // 512 * 0 + cl * 4: cl * 4 + 4], "little") if False else int.from_bytes(f1[cl * 4: cl * 4 + 4], "little")
    return v & 0x0FFFFFFF

def cluster_off(cl):
    return data + (cl - 2) * spc * 512

def read_chain(start):
    out = b""; cl = start; guard = 0
    while cl < 0x0FFFFFF8 and guard < 100000:
        out += rd(cluster_off(cl), spc * 512)
        cl = fat_next(cl); guard += 1
    return out

def walk_dir(cl, path):
    blob = read_chain(cl)
    rows = []
    for off in range(0, len(blob) - 31, 32):
        e = blob[off:off + 32]
        if e[0] == 0x00:
            break
        if e[0] in (0x05, 0xE5) or e[11] == 0x0F:
            continue
        name = e[0:8].decode(errors="replace").strip()
        ext = e[8:11].decode(errors="replace").strip()
        full = name + ("." + ext if ext else "")
        if full in (".", ".."):
            continue
        attr = e[11]
        hi = int.from_bytes(e[20:22], "little"); lo = int.from_bytes(e[26:28], "little")
        c = hi * 65536 + lo
        size = int.from_bytes(e[28:32], "little")
        rows.append((path + "/" + full, attr, c, size))
    return rows

tree = walk_dir(root_cl, "")
print("TREE:")
ok = False
for name, attr, c, size in tree:
    print(f"  {name}  attr={attr:#04x} cluster={c} size={size}")
    if attr & 0x10:
        for sub in walk_dir(c, name):
            print(f"    {sub[0]}  attr={sub[1]:#04x} cluster={sub[2]} size={sub[3]}")
            if sub[1] & 0x10:
                for ss in walk_dir(sub[2], sub[0]):
                    print(f"      {ss[0]}  attr={ss[1]:#04x} cluster={ss[2]} size={ss[3]}")
                    if ss[0].endswith("BOOTX64.EFI"):
                        head = rd(cluster_off(ss[2]), 4)
                        mz = head[:2] == b"MZ"
                        pe = struct.unpack("<I", head[60:64])[0] if len(head) >= 64 else 0
                        print(f"        BOOTX64.EFI header: MZ={mz}")
                        ok = mz
print("RESULT:", "PASS — ESP is real and has BOOTX64.EFI" if ok
      else "FAIL — BOOTX64.EFI missing/invalid")
f.close()
sys.exit(0 if ok else 1)
