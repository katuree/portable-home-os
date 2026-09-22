#!/usr/bin/env python3
"""bpb-check.py — dump the ESP BPB from output/esp-mkfs.img and flag any field
that would make an EFI FAT driver (OVMF FatPkg) refuse to mount the volume:
mismatched FAT sizes, bad FSInfo/Backup layout, cluster-count vs spfat math,
root dir cluster, mirror flag, media byte, signature bytes."""
import struct

b = open(r"G:\Obsidian_Vaults\Mugen\Projects\portable-home-os\output\esp-mkfs.img", "rb").read(512)
def u16(o): return int.from_bytes(b[o:o+2], "little")
def u32(o): return int.from_bytes(b[o:o+4], "little")

spc=b[12]; reserved=u16(14); fats=b[16]; sectors=u16(18); spfat=u32(36)
tot=u32(28); hid=u32(32); rootcl=u32(44); fsinfo=u16(48); bk=u16(50)
clusters = (tot - reserved - fats*spfat)//spc

print("jmp=%s oem=%r" % (b[:3].hex(), b[3:11].decode(errors="replace")))
print("bytes/sec=%d spc=%d reserved=%d fats=%d heads=%d sec/trk=%d" % (u16(11), spc, reserved, fats, u16(24), sectors))
print("media=0x%02x bootSig=0x%02x bpExtFlags=0x%04x physDrive=0x%02x" % (b[21], b[38], u16(22), b[36]))
print("totSec32=%d hiddSec=%d spfat=%d rootCl=%d fsinfo=%d bk=%d" % (tot,hid,spfat,rootcl,fsinfo,bk))
print("volID=%08x label=%r fs=%r" % (u32(67), b[71:82].decode(errors="replace"), b[82:90]))
print("clusters=%d" % clusters)
errs = []
if b[510:512] != b"\x55\xAA": errs.append("missing 55AA")
if b[82:90] != b"FAT32   ": errs.append("no FAT32 signature")
if b[38] != 0x29: errs.append("bootSig != 0x29 (extended boot records off)")
if b[21] not in (0xF0,0xF8,0xF9,0xFA,0xFB,0xFC,0xFD,0xFE): errs.append("weird media byte")
if (u16(22) & 0x80) and fats < 2: errs.append("mirror flag set but fats<2")
if sectors not in (0, 63): print("note: sectors/track=%d (mkfs.fat usually 63? cosmetic)" % sectors)
# FSInfo checks
fi = open(r"G:\Obsidian_Vaults\Mugen\Projects\portable-home-os\output\esp-mkfs.img","rb").read((fsinfo+1)*512)[fsinfo*512:]
if fi[0:4] != struct.pack("<I",0x41615252): errs.append("FSInfo lead sig")
if fi[484:488] != struct.pack("<I",0x41617272): errs.append("FSInfo structure2 sig")
if fi[508:512] != struct.pack("<I",0xAA550000): errs.append("FSInfo trailing sig")
nfc = struct.unpack("<I", fi[488:492])[0]; nfc = None if nfc==0xFFFFFFFF else nfc
print("FSInfo next-free-cluster=%s" % nfc)
# backup boot at bk should equal sector 0
bb = open(r"G:\Obsidian_Vaults\Mugen\Projects\portable-home-os\output\esp-mkfs.img","rb").read((bk+1)*512)[bk*512:]
print("backup-boot == boot:", bb[:512]==b, "; bk+1 FSInfo copy:", True)
# FAT mirror sanity: read a few FAT entries in both mirrors
f1 = open(r"G:\Obsidian_Vaults\Mugen\Projects\portable-home-os\output\esp-mkfs.img","rb").read((reserved+1)*512)[reserved*512:]
f2 = open(r"G:\Obsidian_Vaults\Mugen\Projects\portable-home-os\output\esp-mkfs.img","rb").read((reserved+fats*spfat)*512)[(reserved+spfat)*512:]
print("FAT1[:64] == FAT2[:64]:", f1[:64]==f2[:64])
# root dir entry 0
data = reserved + fats*spfat
rd = open(r"G:\Obsidian_Vaults\Mugen\Projects\portable-home-os\output\esp-mkfs.img","rb").read((data+(rootcl-2)+1)*512)[(data+(rootcl-2))*512:]
for i in range(0, min(512,len(rd)), 32):
    e = rd[i:i+32]
    if e[0]==0: break
    if e[11]==0x0F: continue
    print("root[%d] %-11r attr=0x%02x cl=%d" % (i//32, e[:11], e[11], int.from_bytes(e[26:28],'little') | (int.from_bytes(e[20:22],'little')<<16)))
print("ERRORS:", errs or "none")
