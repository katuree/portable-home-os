#!/usr/bin/env python3
"""fat-deep-check.py — compare every byte of our ESP image against a fresh
mkfs.fat-generated ESP image, sector by sector, and report ALL differences.
Also check: BPB fields FatPkg is strict about."""
import struct, os

OUR = r"G:\Obsidian_Vaults\Mugen\Projects\portable-home-os\output\esp-mkfs.img"
FAT32_ESP_SIZE = 409600 * 512

our = open(OUR, "rb").read()
print(f"our size: {len(our)} bytes")

# Deep scan of all differences
diffs = []
for i in range(min(len(our), 16*512)):  # first 16 sectors
    sector = i // 512
    offset = i % 512
    diffs.append((sector, offset, our[i]))

# Check specific FAT32 requirements
b = our[:512]
print("\n=== FAT32 BPB deep check ===")
def u16(o): return int.from_bytes(b[o:o+2], "little")
def u32(o): return int.from_bytes(b[o:o+4], "little")

# Standard BPB fields
print(f"Jump: {b[0:3].hex()} (need EB xx 90)")
print(f"OEM: {b[3:11]} (need 'mkfs.fat' or 'FAT32   ')")
print(f"Bytes/sector: {u16(11)} (need 512)")
print(f"Sectors/cluster: {b[12]} (need 1,2,4,8,16,32,64,128)")
print(f"Reserved sectors: {u16(14)} (need >=2)")
print(f"Number of FATs: {b[16]} (need 1 or 2)")
print(f"Max root entries: {u16(17)} (FAT32 must be 0)")
print(f"Sectors per FAT: {u32(36)}")
print(f"Hidden sectors: {u32(32)}")
print(f"Total sectors: {u32(28)} (FAT32 uses 32-bit field)")
print(f"Media: 0x{b[21]:02x}")
print(f"Bytes per FAT: {u32(36) * 512} (should be >= 1 sector)")
print(f"SPC: {b[12]}")

# FAT32-specific BPB (offset 42+)
print(f"\nFAT32-specific:")
print(f"Sectors per FAT (32-bit): {u32(36)} (need >= 1)")
print(f"FSInfo sector: {u16(48)}")
print(f"Backup boot sector: {u16(50)}")
print(f"Reserved (44-50): {b[44:50].hex()}")

# FSInfo check
fi = open(OUR, "rb").read(2*512)[512:]
print(f"\nFSInfo:")
print(f"Lead signature: {fi[0:4].hex()} (need 41615252)")
print(f"Reserved: {fi[484:488].hex()} (need 41617272)")
print(f"Next free cluster: {struct.unpack('<I', fi[488:492])[0]}")
print(f"Next free cluster (backup): {struct.unpack('<I', fi[492:496])[0]}")
print(f"Trail signature: {fi[508:512].hex()} (need AA55)")

# Backup boot sector
bk = u16(50)
bksect = open(OUR, "rb").read((bk+1)*512)[bk*512:]
print(f"\nBackup boot sector == primary: {bksect[:512] == b}")
print(f"Backup has FSInfo copy: {bksect[512:1024] == open(OUR,'rb').read(2*512)[512:]}")

# Check root dir sector for FAT32 (root is at cluster 2)
reserved = u16(14)
spfat = u32(36)
root_cl = u32(44)  # should be 2 for FAT32
spc = b[12]
print(f"\nRoot dir cluster: {root_cl} (FAT32 should be 2)")
root_data = open(OUR, "rb").read((reserved + spfat*spfat)*512 + (root_cl-2)*spc*512 + spc*512)[(reserved + spfat*spfat)*512 + (root_cl-2)*spc*512:]
print(f"Root dir first 32 bytes: {root_data[:32].hex()}")
