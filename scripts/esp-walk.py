#!/usr/bin/env python3
"""esp-walk.py — independent FAT32 walker: mounts p1 of the disk image the way
an OS/EDK2 would (BPB -> FSInfo -> FAT chains -> directories) and dumps the
tree. Cross-checks esp-build.py output without trusting it."""
import struct, sys, os

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
IMG = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "output", "alpine-ram.img")
f = open(IMG, "rb")

f.seek(446); mbr = f.read(16 * 4)
p1t, p1s, p1n = mbr[4], int.from_bytes(mbr[8:12], "little"), int.from_bytes(mbr[12:16], "little")
p2t, p2s, p2n = mbr[20], int.from_bytes(mbr[24:28], "little"), int.from_bytes(mbr[28:32], "little")
print(f"MBR: p1 type=0x{p1t:02X} start={p1s} size={p1n} | p2 type=0x{p2t:02X} start={p2s} size={p2n}")
assert p1t == 0xEF, "p1 not ESP type"

f.seek(p1s * 512); bs = f.read(512)
u16 = lambda o: struct.unpack("<H", bs[o:o+2])[0]
u32 = lambda o: struct.unpack("<I", bs[o:o+4])[0]
spc, rsvd, nfats = bs[13], u16(14), bs[16]
rootcl, fsinfo, bkboot, spfat = u32(44), u16(48), u16(50), u32(36)
totsec = u32(28); hidden = u32(32)
clusters = (totsec - rsvd - nfats * spfat) // spc
print(f"BPB: spc={spc} rsvd={rsvd} fats={nfats} spfat={spfat} rootcl={rootcl} fsinfo={fsinfo} "
      f"bkboot={bkboot} totsec={totsec} hidden={hidden} clusters={clusters} "
      f"sig={bs[510:512].hex()} id={bs[82:90]!r}")
assert bs[510:512] == b"\x55\xAA" and bs[82:90] == b"FAT32   "

f.seek(p1s * 512 + fsinfo * 512); fi = f.read(512)
print(f"FSInfo: sig1={int.from_bytes(fi[0:4],'little'):#010x} sig2={int.from_bytes(fi[488:492],'little'):#010x} "
      f"free={int.from_bytes(fi[480:484],'little')} next={int.from_bytes(fi[484:488],'little')} trail={fi[510:512].hex()}")
f.seek(p1s * 512 + bkboot * 512); bb = f.read(512)
print("backup boot identical:", bb[:450] == bs[:450] and bb[510:512] == b"\x55\xAA")

f.seek(p1s * 512 + rsvd * 512); fat1 = f.read(spfat * 512)
f.seek(p1s * 512 + (rsvd + spfat) * 512); fat2 = f.read(spfat * 512)
print("FAT1 == FAT2:", fat1 == fat2)
def fat(n): return struct.unpack("<I", fat1[n*4:n*4+4])[0] & 0x0FFFFFFF
def chain(c):
    out, seen = [], set()
    while c < 0x0FFFFFF8:
        assert 2 <= c < clusters + 2 and c not in seen, ("bad FAT chain at", c)
        seen.add(c); out.append(c); c = fat(c)
    return out

data = rsvd + nfats * spfat
def readcl(c):
    f.seek(p1s * 512 + (data + (c - 2) * spc) * 512)
    return f.read(512 * spc)

def dirent_name(e):
    return (e[:8].decode(errors="replace").strip() +
            ("." + e[8:11].decode(errors="replace").strip() if e[8:11].strip() else "")).rstrip(".")

def walkdir(c, path, depth=0):
    assert depth < 20, "dir depth explosion — corrupt tree"
    for sec in chain(c):
        d = readcl(sec)
        for j in range(0, len(d), 32):
            e = d[j:j+32]
            if e[0] == 0: continue
            if e[11] & 0x08: continue
            nm = dirent_name(e)
            if nm in (".", ".."): continue
            c2 = (int.from_bytes(e[20:22], "little") << 16) | int.from_bytes(e[26:28], "little")
            sz = int.from_bytes(e[28:32], "little")
            if e[11] & 0x10:
                print(f"{path}/{nm}/  (cl {c2})")
                walkdir(c2, f"{path}/{nm}", depth+1)
            else:
                ch = chain(c2)
                print(f"{path}/{nm}  {sz} bytes, {len(ch)} clusters")
walkdir(rootcl, "")

def cat(path):
    parts = path.split("/")
    c = rootcl
    for p in parts:
        found = None
        for sec in chain(c):
            d = readcl(sec)
            for j in range(0, len(d), 32):
                e = d[j:j+32]
                if e[0] == 0: break
                if dirent_name(e).upper() == p.upper():
                    found = (int.from_bytes(e[20:22], "little") << 16 | int.from_bytes(e[26:28], "little"),
                             int.from_bytes(e[28:32], "little"))
            if found: break
        assert found, f"path {path} not found at {p}"
        c, sz = found
    return c, sz

c, sz = cat("EFI/BOOT/BOOTX64.EFI")
blob = b"".join(readcl(x) for x in chain(c))[:sz]
pe = struct.unpack("<I", blob[60:64])[0]
print(f"BOOTX64.EFI: {sz}B MZ={blob[:2]!r} PE@{pe:#x}={blob[pe:pe+4]!r} machine={struct.unpack('<H', blob[pe+4:pe+6])[0]:#x}")
assert blob[:2] == b"MZ" and blob[pe:pe+4] == b"PE\x00\x00" and struct.unpack("<H", blob[pe+4:pe+6])[0] == 0x8664

c, sz = cat("EFI/BOOT/GRUB/GRUB.CFG")
print("GRUB.CFG:", b"".join(readcl(x) for x in chain(c))[:sz].decode())
print("WALK OK")
