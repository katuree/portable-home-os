#!/usr/bin/env python3
"""Create a manual FAT32 ESP image with correct directory entries."""
import struct, os

ROOT = r"G:\Obsidian_Vaults\Mugen\Projects\portable-home-os"
OUT = os.path.join(ROOT, "output")
SIZE = 409600 * 512
img = bytearray(open(os.path.join(OUT, "esp-spec.img"), 'rb').read())

reserved = 32; spfat = 3151; fats = 2; spc = 1; root_cl = 2
P1_SECTORS = 409600; SECTOR = 512
data_start_sectors = reserved + fats * spfat  # 6334
cl_count = (P1_SECTORS - reserved - fats * spfat) // spc  # 403266
EOC = 0x0FFFFFF8

# FAT
fat = bytearray(spfat * SECTOR)
struct.pack_into("<I", fat, 0, 0x0FFFFFF8)
struct.pack_into("<I", fat, 4, 0x0FFFFFFF)
# Root dir (cluster 2) — EOC since it's a fixed location
struct.pack_into("<I", fat, 8, 0x0FFFFFF8)
# EFI dir (cluster 3) — EOC since it's the only subdirectory
struct.pack_into("<I", fat, 12, 0x0FFFFFF8)
# BOOT dir (cluster 6) — EOC
struct.pack_into("<I", fat, 24, 0x0FFFFFF8)

def dirent(name, attr, cl, size=0):
    e = bytearray(32)
    b_name, _, e_name = name.partition(".")
    e[:8] = b_name.upper().ljust(8)[:8].encode('ascii')
    e[8:11] = e_name.upper().ljust(3)[:3].encode('ascii')
    e[11] = attr
    e[20:22] = struct.pack("<H", (cl >> 16) & 0xFFFF)
    e[26:28] = struct.pack("<H", cl & 0xFFFF)
    e[28:32] = struct.pack("<I", size)
    return bytes(e)

DIR = 0x10
FILE = 0x20

# Volume label (mkfs.fat style: space-padded name in all 11 bytes)
vol = dirent("HOMEOS_ESP", 0x08, 0, 0)

# Root dir (cluster 2)
root_dir = bytearray(512)
root_dir[:32] = vol
root_dir[32:64] = dirent("EFI", DIR, 3)
root_dir[64:96] = dirent("BOOT", DIR, 6)
img[data_start_sectors*SECTOR:data_start_sectors*SECTOR+512] = root_dir

# EFI dir (cluster 3)
efi_dir = bytearray(512)
efi_dir[:32] = dirent(".", DIR, 3)
efi_dir[32:64] = dirent("..", DIR, 2)
efi_dir[64:96] = dirent("BOOT", DIR, 6)
img[(data_start_sectors+1)*SECTOR:(data_start_sectors+1)*SECTOR+512] = efi_dir

# BOOT dir (cluster 6)
boot_dir = bytearray(512)
boot_dir[:32] = dirent(".", DIR, 6)
boot_dir[32:64] = dirent("..", DIR, 3)
boot_dir[64:96] = dirent("GRUB", DIR, 9)
img[(data_start_sectors+4)*SECTOR:(data_start_sectors+4)*SECTOR+512] = boot_dir

# GRUB dir (cluster 9)
grub_dir = bytearray(512)
grub_dir[:32] = dirent(".", DIR, 9)
grub_dir[32:64] = dirent("..", DIR, 6)
# BOOTX64.EFI in GRUB/ dir at cluster 10 (1657 clusters)
grub_dir[64:96] = dirent("BOOTX64", 0x20, 10, 847872)
img[(data_start_sectors+7)*SECTOR:(data_start_sectors+7)*SECTOR+512] = grub_dir

# BOOTX64.EFI chain (clusters 10 to 10+n_efi-1)
efi_bin = open(os.path.join(ROOT, "donor", "iso", "bootx64.efi"), "rb").read()
n_efi = (len(efi_bin) + 511) // 512
for i in range(n_efi):
    if i == n_efi - 1:
        struct.pack_into("<I", fat, (10+i)*4, EOC)
    else:
        struct.pack_into("<I", fat, (10+i)*4, 10+i+1)
for i in range(n_efi):
    sector_off = (data_start_sectors + (10 + i - 2) * spc) * SECTOR
    img[sector_off:sector_off+512] = efi_bin[i*512:(i+1)*512]

# GRUB.CFG in BOOT/GRUB/ dir at cluster 1667
grub_cfg = (b"set timeout=3\nset default=0\n"
            b'menuentry "Portable Home OS (UEFI)" {\n'
            b'  linux (,2)/boot/vmlinuz-virt root=UUID=d5ca4451-0959-4eba-960a-9b45b80b6e16 modules=sd-mod,usb-storage,ext4 quiet console=ttyS0,115200 console=t0\n'
            b'  initrd (,2)/boot/initramfs-virt\n}\n')
n_cfg = (len(grub_cfg) + 511) // 512
grub_cfg_cl = 10 + n_efi  # cluster 1667
struct.pack_into("<I", fat, grub_cfg_cl*4, EOC)
# Add GRUB.CFG entry to GRUB/ dir
grub_dir[96:128] = dirent("GRUB.CFG", FILE, grub_cfg_cl, len(grub_cfg))
img[(data_start_sectors+7)*SECTOR:(data_start_sectors+7)*SECTOR+512] = grub_dir
for i in range(n_cfg):
    sector_off = (data_start_sectors + (grub_cfg_cl + i - 2) * spc) * SECTOR
    img[sector_off:sector_off+512] = grub_cfg[i*512:(i+1)*512]

# Zero remaining FAT
for cl in range(12, cl_count + 2):
    struct.pack_into("<I", fat, cl*4, 0)

# Write FATs
img[32*SECTOR:32*SECTOR+spfat*SECTOR] = bytes(fat)
img[(32+spfat)*SECTOR:(32+spfat)*SECTOR+spfat*SECTOR] = bytes(fat)

# Write to file
outpath = os.path.join(OUT, "esp-manual.img")
with open(outpath, 'wb') as f:
    f.write(bytes(img))
print(f"Wrote {outpath}: {os.path.getsize(outpath)} bytes")

# Verify root dir
rd = img[data_start_sectors*SECTOR:data_start_sectors*SECTOR+512]
print(f"\nRoot dir:")
for i in range(0, min(96, 512), 32):
    entry = rd[i:i+32]
    name = entry[:8].decode(errors='replace').rstrip() + '.' + entry[8:11].decode(errors='replace').rstrip()
    attr = entry[11]
    cl = int.from_bytes(entry[26:28], 'little') | (int.from_bytes(entry[20:22], 'little') << 16)
    print(f"  {name:12s} attr=0x{attr:02x} cl={cl}")

# Verify FAT chains
print(f"\nFAT[0]=0x{struct.unpack_from('<I', fat, 0)[0]:08x}")
print(f"FAT[2]=0x{struct.unpack_from('<I', fat, 8)[0]:08x}")
print(f"FAT[3]=0x{struct.unpack_from('<I', fat, 12)[0]:08x}")
print(f"FAT[6]=0x{struct.unpack_from('<I', fat, 24)[0]:08x}")
print(f"FAT[10]=0x{struct.unpack_from('<I', fat, 40)[0]:08x}")
print(f"FAT[11]=0x{struct.unpack_from('<I', fat, 44)[0]:08x}")
print(f"FAT[1766]=0x{struct.unpack_from('<I', fat, 1766*4)[0]:08x}")  # last cluster of BOOTX64.EFI
