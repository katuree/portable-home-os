#!/usr/bin/env python3
"""esp-selfextract.py — walk MY written FAT from inside alpine-ram.img exactly the
way EDK2's FAT driver does, and report every directory entry + the BOOTX64.EFI
first-cluster chain. Prints anomalies that EDK2 would also choke on."""
import hashlib, os, struct
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
IMG = os.path.join(ROOT, "output", "alpine-ram.img")
P1 = 2048
h = open(IMG, "rb")
h.seek(P1 * 512); bpb = h.read(512)
g = lambda b, o, n=2: int.from_bytes(b[o:o+n], "little")
spc = bpb[13]; reserved = g(bpb,14); fats = bpb[16]; spfat = g(bpb,32,4); root_cl = g(bpb,44,4)
data_start = reserved + fats * spfat
print(f"BPB: spc={spc} reserved={reserved} fats={fats} spfat={spfat} root_cl={root_cl} data_start_sector={data_start}")
def rd(sector, n=512):
    h.seek(P1*512 + sector*512); return h.read(n)
fat1 = rd(reserved, spfat*512)
def nxt(cl): return int.from_bytes(fat1[cl*4:cl*4+4], "little") & 0x0FFFFFFF
def chain(cl):
    out = bytearray()
    seen = set()
    while cl < 0x0FFFFFF8:
        if cl in seen:
            print(f"!! FAT cycle at {cl}")
            break
        seen.add(cl)
        out += rd(data_start + (cl-2)*spc, 512*spc)
        cl = nxt(cl)
    return bytes(out)
def dumpdir(cl, name):
    d = chain(cl)
    print(f"-- dir {name} (cluster {cl}) {len(d)} bytes --")
    for i in range(0, min(len(d), 12*32), 32):
        e = d[i:i+32]
        if e[0] == 0: break
        if e[11] == 0x0F: continue
        nm = e[:11].decode(errors="replace")
        cl2 = (g(e,20,2) << 16) | g(e,26,2)
        sz = g(e,28,4)
        print(f"   {nm!r:16} attr={e[11]:#04x} cl={cl2} size={sz}")
    return d
d = dumpdir(root_cl, "ROOT")
efi = next((i for i in range(0,len(d),32) if d[i:i+11].decode(errors='replace').strip().upper()=='EFI'), None)
if efi is not None:
    e = d[efi:efi+32]
    efi_cl = (g(e,20,2) << 16) | g(e,26,2)
    dumpdir(efi_cl, "EFI")
    de = chain(efi_cl)
    boot = next((i for i in range(0,len(de),32) if de[i:i+11].decode(errors='replace').strip().upper()=='BOOT'), None)
    if boot is not None:
        eb = de[boot:boot+32]
        boot_cl = (g(eb,20,2) << 16) | g(eb,26,2)
        dumpdir(boot_cl, "EFI\\BOOT")
        db = chain(boot_cl)
        bx = next((i for i in range(0,len(db),32) if db[i:i+11].decode(errors='replace').strip().upper().startswith('BOOTX64')), None)
        if bx is not None:
            e2 = db[bx:bx+32]
            bx_cl = (g(e2,20,2) << 16) | g(e2,26,2)
            sz = g(e2,28,4)
            data = chain(bx_cl)[:sz]
            print(f"BOOTX64.EFI cluster={bx_cl} size={sz} extracted={len(data)} sha256={hashlib.sha256(data).hexdigest()[:16]}")
            don = open(os.path.join(ROOT,'donor','iso','bootx64.efi'),'rb').read()
            print(f"donor bootx64.efi {len(don)} sha256={hashlib.sha256(don).hexdigest()[:16]} -> {'MATCH' if data==don else 'DIFFER'}")
