#!/usr/bin/env python3
"""check-cfg-paths.py — verify GRUB.CFG placement + prefix resolution against
the CURRENT on-disk p1, no boot cycle needed. Raw sector walk (no deps).

$root resolves to where BOOTX64.EFI was loaded from (ESP root for the default
removable path \\EFI\\BOOT\\BOOTX64.EFI), so prefix=/boot/grub means GRUB seeks
<ESP>/boot/grub/grub.cfg — i.e. /BOOT/GRUB/GRUB.CFG on the ESP.
"""
import hashlib, re, sys, os

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
IMG = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "output", "alpine-ram.img")
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import esp_guard
# Canonical ESP geometry written by mk_esp.py: 160 MiB at LBA 2048.
P1_START = 2048
P1_SECTORS = 327680
esp_guard.require(IMG, P1_START, P1_SECTORS)

f = open(IMG, "rb"); P1 = P1_START * 512
f.seek(P1); bpb = f.read(512)
spc = bpb[13] or 1
reserved = int.from_bytes(bpb[14:16], "little"); fats = bpb[16]
spfat = int.from_bytes(bpb[36:40], "little")
root_cl = int.from_bytes(bpb[44:48], "little")
f.seek(P1 + reserved * 512); fat = f.read(spfat * 512)

def nxt(cl): return int.from_bytes(fat[cl*4:cl*4+4], "little") & 0x0FFFFFFF
data = reserved + fats * spfat

def chain(cl):
    out = b""; seen_cl = set()
    while cl < 0x0FFFFFF8 and cl not in seen_cl:
        seen_cl.add(cl)
        f.seek(P1 + (data + (cl - 2) * spc) * 512)
        out += f.read(512 * spc); cl = nxt(cl)
    return out

def dname(e):
    """Proper 8.3 rendering: bytes 0-8 + '.' + bytes 8-11 (strip padding)."""
    b = e[0:8].decode(errors="replace").rstrip()
    x = e[8:11].decode(errors="replace").rstrip()
    return f"{b}.{x}" if x else b

def entries(buf):
    """Yield (name, attr, cluster, size, is_dot)."""
    for i in range(0, len(buf), 32):
        e = buf[i:i+32]
        if e[0] == 0: break
        if e[0] == 0xE5 or e[11] == 0x0F: continue  # deleted / LFN record
        if e[0] == 0x2E and e[1] in (0x20, 0x2E): continue  # . / ..
        nm = dname(e)
        if nm in (".", ".."):
            yield nm, e[11], 0, 0, True
            continue
        cl = int.from_bytes(e[26:28], "little") | (int.from_bytes(e[20:22], "little") << 16)
        yield nm, e[11], cl, int.from_bytes(e[28:32], "little"), False

def walk_tree():
    """BFS from root_cl, skipping '.'/'..' entries explicitly."""
    queue = [(root_cl, "/")]
    done = set()
    while queue:
        cl, path = queue.pop(0)
        if cl in done: continue
        done.add(cl)
        for nm, attr, c, size, isdot in entries(chain(cl)):
            if isdot: continue
            p = path + nm
            yield (p, attr, c, size)
            if attr & 0x10:
                queue.append((c, p + "/"))

items = list(walk_tree())
cfgs = []
for p, attr, c, size in items:
    kind = "DIR " if attr & 0x10 else "FILE"
    print(f"{kind} {p} ({size})")
print()
for p, attr, c, size in items:
    if attr & 0x10: continue
    blob = chain(c)[:size]
    h = "sha256=" + hashlib.sha256(blob).hexdigest()[:12]
    up = p.upper()
    if "BOOTX64" in up:
        print(f"FILE {p} ({size}) {h}  MZ={blob[:2] == b'MZ'}")
        hints = sorted(set(re.findall(rb"set prefix=[^\n\x00]*", blob)))
        print("   'set prefix=' in EFI binary:", [x.decode() for x in hints] or "(none — prefix is compiled-in, see below)")
    if "GRUB" in up and "CFG" in up.replace(".", ""):
        print(f"FILE {p} ({size}) {h}")
        for line in blob.decode(errors="replace").splitlines():
            if line.strip(): print("   |", line)
        cfgs.append(blob)
    elif "BOOTX64" not in up and not (attr & 0x10):
        print(f"FILE {p} ({size}) {h}")

print()
paths = {p.upper() for p, a, c, s in items if not (a & 0x10)}
print("placement check (dual hedge vs prefix=/boot/grub):")
for want in ("/EFI/BOOT/BOOTX64.EFI", "/EFI/BOOT/GRUB/GRUB.CFG", "/BOOT/GRUB/GRUB.CFG"):
    print(f"  {want}: {'PRESENT' if want in paths else 'ABSENT'}")
print("GRUB.CFG copies:", len(cfgs), "; all identical:", len({hashlib.sha256(b).hexdigest() for b in cfgs}) <= 1)
