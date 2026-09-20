#!/usr/bin/env python3
"""esp-fixer.py — format output/alpine-ram.img partition 1 (sectors
2048..411647) as a REAL minimal FAT32 ESP, host-side, containing:

    /EFI/BOOT/BOOTX64.EFI   (placeholder PE stub; replaced by grub payload)
    /GRUB/GRUB.CFG          (kernel command line pointing at (,2) = ext4 root)
    /BOOT/                  (empty dir; kernel stays on p2)

Writes BPB + FSInfo + backup boot sector + FATs + directory clusters directly
into the image file. MBR and p2 (ext4 root) untouched. Idempotent.

Verify after:  python scripts/verify-esp.py   (walks the FAT like an OS would)
"""
import math, os, struct

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
IMG = os.path.join(ROOT, "output", "alpine-ram.img")

P1_START = 2048
P1_SECTORS = 409600
SECTOR = 512
VOL = b"HOMEOS_ESP"

# ---------------- geometry (mkfs.vfat -F 32 defaults) ----------------
# IMPORTANT: FAT area must start right after reserved sectors; FSInfo (reserved+1)
# and backup boot (reserved-2, +1) all live INSIDE the reserved area.
# With reserved=6 the layout is: 0=boot, 4=bkboot, 5=bkFSInfo, 6=FAT1 -> FSInfo
# sector 7 would land on FAT1 byte 512 (collision). Real mkfs.vfat uses
# reserved=32 or fsinfo=1. We choose reserved=8: sectors 0=boot, 6=bkboot,
# 7=bkFSInfo, 1=FSInfo? No: mkfs puts FSInfo at reserved-3? Keep it simple and
# correct: reserved=8, fsinfo=1, bkboot=6 (backup boot at 6, backup FSInfo at 7),
# FAT1 starts at sector 8. No collisions.
reserved, spc, fats = 8, 8, 2
spfat = 599
def fat_sectors(cl):
    return math.ceil((cl + 2) * 4 / SECTOR)
for _ in range(50):
    cl = (P1_SECTORS - reserved - fats * spfat) // spc
    sf = fat_sectors(cl)
    if sf == spfat:
        break
    spfat = sf
cl_count = (P1_SECTORS - reserved - fats * spfat) // spc
data_start = reserved + fats * spfat
fsinfo = 1          # FSInfo right after boot sector (inside reserved)
bkboot = 6          # backup boot at 6, backup FSInfo at 7 (inside reserved, before FATs at 8)
print(f"geom: reserved={reserved} spc={spc} fats={fats} spfat={spfat} "
      f"clusters={cl_count} data_sector={data_start}")

# ---------------- allocation plan ----------------
# Reserve sectors 2..7 (clusters 0-0 not used; but cluster numbers map to data
# area AFTER FATs, so any cluster id is fine. The old bug was sector-collision
# from the 1-sector put() truncation, now fixed. We still keep the layout tidy.
next_cl = [2]
def take(n=1):
    c = next_cl[0]
    next_cl[0] += n
    assert next_cl[0] - 2 <= cl_count, "out of clusters"
    return c

root_cl    = take()
efi_cl     = take()
grub_cl    = take()   # \GRUB
bootdir_cl = take()   # \BOOT   (avoid name clash in listing: short names differ anyway)
bootx64_cl = take(8)  # 32 KiB placeholder BOOTX64.EFI  (never let this equal fsinfo/bkboot)
grubcfg_cl = take()   # GRUB.CFG
boot_cl    = take()   # \EFI\BOOT  (allocated last: keep its cluster away from reserved area)

def d11(name):
    name = name.upper()
    if "." in name:
        b, e = name.split(".", 1)
    else:
        b, e = name, ""
    return b.ljust(8)[:8].encode() + e.ljust(3)[:3].encode()

def ent(name, attr, cl, size=0):
    e = bytearray(32)
    e[0:11] = d11(name)
    e[11] = attr
    e[20:22] = struct.pack("<H", (cl >> 16) & 0xFFFF)
    e[26:28] = struct.pack("<H", cl & 0xFFFF)
    e[28:32] = struct.pack("<I", size)
    return bytes(e)

DIR, FILE = 0x10, 0x20

grub_cfg = (b"set timeout=3\nset default=0\n"
            b'menuentry "Portable Home OS (UEFI)" {\n'
            b"  linux (,2)/boot/vmlinuz-virt "
            b"root=UUID=d5ca4451-0959-4eba-960a-9b45b80b6e16 "
            b"modules=sd-mod,usb-storage,ext4 quiet "
            b"console=ttyS0,115200 console=tty0\n"
            b"  initrd (,2)/boot/initramfs-virt\n}\n")

root_entries = [ent("EFI", DIR, efi_cl), ent("GRUB", DIR, grub_cl),
                ent("BOOT", DIR, bootdir_cl)]
efi_entries = [ent(".", DIR, efi_cl), ent("..", DIR, root_cl),
               ent("BOOT", DIR, boot_cl)]
boot_entries = [ent(".", DIR, boot_cl), ent("..", DIR, efi_cl),
                ent("BOOTX64.EFI", FILE, bootx64_cl, 8 * spc * SECTOR)]
grub_entries = [ent(".", DIR, grub_cl), ent("..", DIR, root_cl),
                ent("GRUB.CFG", FILE, grubcfg_cl, len(grub_cfg))]
bootdir_entries = [ent(".", DIR, bootdir_cl), ent("..", DIR, root_cl)]

def pad(b):
    return b + b"\x00" * ((-len(b)) % SECTOR)

# ---------------- FAT map ----------------
EOC = 0x0FFFFFF8
FAT_ENTRIES = {0: 0x0FFFFFF8, 1: 0x0FFFFFFF}
for dcl in (root_cl, efi_cl, boot_cl, grub_cl, bootdir_cl):
    FAT_ENTRIES[dcl] = EOC
for i in range(8):
    c = bootx64_cl + i
    FAT_ENTRIES[c] = EOC if i == 7 else c + 1
FAT_ENTRIES[grubcfg_cl] = EOC

def pack_fat():
    out = bytearray()
    for k in range(cl_count + 2):
        v = FAT_ENTRIES.get(k, 0)
        out.extend(struct.pack("<I", v & 0x0FFFFFFF))
    out += b"\x00" * ((-len(out)) % SECTOR)
    return out[:spfat * SECTOR]

# ---------------- boot sector ----------------
bs = bytearray(SECTOR)
bs[0:11] = b"mkfs.fat \x90\x90"
bs[11:13] = struct.pack("<H", SECTOR)
bs[13] = spc
bs[14:16] = struct.pack("<H", reserved)
bs[16] = fats
bs[17:19] = struct.pack("<H", 0)
bs[19:21] = struct.pack("<H", 0)
bs[21] = 0xF8
bs[22:24] = struct.pack("<H", 0)
bs[24:26] = struct.pack("<H", 0x3F)          # heads (LBA-ish geometry)
bs[26:30] = struct.pack("<I", 0)
bs[30:34] = struct.pack("<I", P1_SECTORS)
bs[36:40] = struct.pack("<I", spfat)
bs[40:42] = struct.pack("<H", 0)
bs[42:44] = struct.pack("<H", 0)
bs[44:48] = struct.pack("<I", root_cl)       # root dir = cluster 2
bs[48:50] = struct.pack("<H", fsinfo)
bs[50:52] = struct.pack("<H", bkboot)
bs[66] = 0x80
bs[82:90] = b"FAT32   "
bs[66] = 0x29                       # extended boot signature present
bs[67:79] = b"0123456789ab"         # volume serial
bs[71:82] = VOL.ljust(11)[:11]      # volume label at 71
bs[90:91] = b"\x00"
bs[510:512] = b"\x55\xAA"

# ---------------- FSInfo ----------------
fi = bytearray(SECTOR)
fi[0:4] = struct.pack("<I", 0x41615252)   # lead signature
fi[488:492] = struct.pack("<I", 0x61417272)  # structure signature
free_clusters = cl_count - (next_cl[0] - 2)
fi[480:484] = struct.pack("<I", free_clusters)  # free count
fi[484:488] = struct.pack("<I", 2)           # next free hint
fi[512-4:512] = b"\x00\x00\x55\xAA"          # trailing sig 0x55AA at 510

# ---------------- assemble p1 region ----------------
region = bytearray(P1_SECTORS * SECTOR)
def put(secc_off, data):
    # data may span multiple sectors; length is authoritative
    region[secc_off*SECTOR:secc_off*SECTOR+len(data)] = data

def cluster_bytes(cl):
    return (data_start + (cl - 2) * spc)

put(0, bytes(bs))
put(fsinfo, bytes(fi))
# NOTE: bkboot == reserved-2 == 4 and bkboot+1 == 5 == fsinfo-2 are fine, but
# 'put(fsinfo,...)' must NOT clobber FAT start (fsinfo=7, FAT starts at reserved=6).
# Correct order: write backup boot + backup FSInfo at 4/5, FSInfo at 7, then FATs.
put(bkboot, bytes(bs))       # sector 4 = backup boot
put(bkboot + 1, bytes(fi))   # sector 5 = backup FSInfo
put(fsinfo, bytes(fi))       # sector 7 = live FSInfo (reserved=6, so FAT starts 6)
fatb = pack_fat()
for n in range(fats):
    put(reserved + n * spfat, fatb)

# directory data (each dir fits its single cluster: 8 sectors = 4096 bytes, plenty)
def write_dir(cl, entries):
    off = (cl - 2) * spc          # sector within data area
    data = pad(b"".join(entries))
    put(data_start + off, data)

write_dir(root_cl, root_entries)
write_dir(efi_cl, efi_entries)
write_dir(boot_cl, boot_entries)
write_dir(grub_cl, grub_entries)
write_dir(bootdir_cl, bootdir_entries)

# GRUB.CFG content
put(data_start + (grubcfg_cl - 2) * spc, grub_cfg)

# BOOTX64.EFI placeholder: minimal PE stub so firmware finds a plausible image
stub = bytearray(8 * spc * SECTOR)
stub[0:2] = b"MZ"
stub[60:64] = struct.pack("<I", 0x100)
stub[0x100:0x104] = b"PE\x00\x00"
stub[0x104:0x106] = struct.pack("<H", 0x8664)   # AMD64
stub[0x106:0x108] = struct.pack("<H", 0)
put(data_start + (bootx64_cl - 2) * spc, bytes(stub))
# ---------------- write into image at P1 ----------------
with open(IMG, "r+b") as f:
    f.seek(P1_START * SECTOR)
    f.write(region)
    # Final authoritative writes (order matters: FSInfo must not be clobbered):
    # 1) FATs, 2) boot sector, 3) backup boot + backup FSInfo, 4) live FSInfo.
    fatb = pack_fat()
    for n in range(fats):
        f.seek(P1_START * SECTOR + (reserved + n * spfat) * SECTOR)
        f.write(fatb[:spfat * SECTOR])
    f.seek(P1_START * SECTOR)
    f.write(bytes(bs))
    f.seek(P1_START * SECTOR + bkboot * SECTOR)
    f.write(bytes(bs))
    f.seek(P1_START * SECTOR + (bkboot + 1) * SECTOR)
    f.write(bytes(fi))
    f.seek(P1_START * SECTOR + fsinfo * SECTOR)
    f.write(bytes(fi))
    f.flush()
    os.fsync(f.fileno())
print(f"WROTE clean FAT32 ESP into p1 of {os.path.basename(IMG)} "
      f"({len(region)} bytes @ sector {P1_START})")
print(f"free clusters: {free_clusters}; files: EFI/BOOT/BOOTX64.EFI "
      f"(placeholder 32K), GRUB/GRUB.CFG, BOOT/ dir")
print("NEXT: python scripts/verify-esp.py  (must show the same tree)")

