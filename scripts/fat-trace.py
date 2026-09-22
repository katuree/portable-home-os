#!/usr/bin/env python3
"""fat-trace.py — trace the ESP FAT chains and dir entries at byte level
against a fresh mk_esp build (esp-mkfs.img). Checks: spc geometry consistency,
root/EFI/BOOT/GRUB chains, BOOTX64 chain length vs filesize."""
import struct

f = open(r"G:\Obsidian_Vaults\Mugen\Projects\portable-home-os\output\esp-mkfs.img", "rb")
b = f.read(512)
def u16(o): return int.from_bytes(b[o:o+2], "little")
def u32(o): return int.from_bytes(b[o:o+4], "little")
spc=b[12]; reserved=u16(14); fats=b[16]; spfat=u32(36); tot=u32(28); rootcl=u32(44)
print("spc=%d reserved=%d fats=%d spfat=%d tot=%d rootcl=%d" % (spc,reserved,fats,spfat,tot,rootcl))
clusters = (tot - reserved - fats*spfat)//spc
print("clusters=%d (FAT capacity=%d entries)" % (clusters, spfat*512//4 - 2))
f.seek(reserved*512); fat = f.read(spfat*512)
def nxt(cl): return int.from_bytes(fat[cl*4:cl*4+4], "little") & 0x0FFFFFFF
def chain_len(cl):
    n=0; seen=set()
    while cl < 0x0FFFFFF8 and cl not in seen:
        seen.add(cl); n+=1; cl=nxt(cl)
    return n, cl >= 0x0FFFFFF8
data = reserved + fats*spfat
def readcl(cl, n=1):
    f.seek((data + (cl-2)*spc)*512); return f.read(512*spc*n)
def entries(buf):
    for i in range(0,len(buf),32):
        e = buf[i:i+32]
        if e[0]==0: break
        if e[11]==0x0F: continue
        nm=(e[:8].rstrip()+b"."+e[8:11].rstrip()).rstrip(b".")
        yield nm, e[11], int.from_bytes(e[26:28],'little')|(int.from_bytes(e[20:22],'little')<<16), int.from_bytes(e[28:32],'little')
root = readcl(rootcl)
print("root:", [(x[0].decode(), "DIR" if x[1]&0x10 else "FILE", x[2], x[3]) for x in entries(root)])
def find(name, buf):
    for x in entries(buf):
        if x[0].decode() == name: return x
def deep():
    e = find("EFI", root)
    ebuf = readcl(e[2])
    print("EFI/:", [(x[0].decode(), "DIR" if x[1]&0x10 else "FILE", x[2], x[3]) for x in entries(ebuf)])
    eb = find("BOOT", ebuf)
    bbuf = readcl(eb[2])
    print("EFI/BOOT/:", [(x[0].decode(), "DIR" if x[1]&0x10 else "FILE", x[2], x[3]) for x in entries(bbuf)])
    bx = find("BOOTX64.EFI", bbuf)
    ln, ok = chain_len(bx[2])
    need = (bx[3]+512*spc-1)//(512*spc)
    print("BOOTX64: filesize=%d chain=%d sectors-of-spc end_ok=%s (need %d)" % (bx[3], ln, ok, need))
    blob = bytearray()
    cl = bx[2]
    while cl < 0x0FFFFFF8:
        blob += readcl(cl); cl = nxt(cl)
    print("BOOTX64 read bytes=%d MZ=%r" % (len(blob), bytes(blob[:2])))
    # BOOT/GRUB
    bt = find("BOOT", root)
    tbuf = readcl(bt[2])
    print("BOOT/:", [(x[0].decode(), "DIR" if x[1]&0x10 else "FILE", x[2], x[3]) for x in entries(tbuf)])
    gr = find("GRUB", tbuf)
    gbuf = readcl(gr[2])
    print("BOOT/GRUB/:", [(x[0].decode(), x[1], x[2], x[3]) for x in entries(gbuf)])
deep()
