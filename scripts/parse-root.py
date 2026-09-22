#!/usr/bin/env python3
b = open(r"G:\Obsidian_Vaults\Mugen\Projects\portable-home-os\output\esp-mkfs.img","rb").read()
reserved = 32; spfat = 3151; spc = 1; root_cl = 2; fats = 2
data_off_sectors = (reserved + fats * spfat) + (root_cl - 2) * spc
data_off = data_off_sectors * 512
root = b[data_off:data_off + spc*512]
for i in range(0, min(128, len(root)), 32):
    e = root[i:i+32]
    if e[0] == 0: break
    if e[11] & 0x10:  # directory
        name = e[:8].decode(errors="replace").rstrip() + "." + e[8:11].decode(errors="replace").rstrip()
        cl = int.from_bytes(e[26:28],"little") | (int.from_bytes(e[20:22],"little") << 16)
        print(f"  DIR {name:12s} -> cluster {cl} attr=0x{e[11]:02x}")
    elif e[11] & 0x08:  # volume label
        name = e[:11].decode(errors="replace").rstrip()
        print(f"  VOL {name}")
    else:
        name = e[:8].decode(errors="replace").rstrip() + "." + e[8:11].decode(errors="replace").rstrip()
        print(f"  FIL {name} attr=0x{e[11]:02x}")
# Also read the subdirs
print()
# EFI dir (cluster 3)
efi_data = b[(data_off_sectors + (3-2)*spc)*512:(data_off_sectors + (3-2)*spc)*512 + spc*512]
print("EFI/ cluster 3:")
for i in range(0, len(efi_data), 32):
    e = efi_data[i:i+32]
    if e[0] == 0: break
    if e[11] & 0x10:
        name = e[:8].decode(errors="replace").rstrip() + "." + e[8:11].decode(errors="replace").rstrip()
        cl = int.from_bytes(e[26:28],"little") | (int.from_bytes(e[20:22],"little") << 16)
        print(f"  DIR {name:12s} -> cluster {cl}")
    elif e[11] & 0x08:
        name = e[:11].decode(errors="replace").rstrip()
        print(f"  VOL {name}")
    else:
        name = e[:8].decode(errors="replace").rstrip() + "." + e[8:11].decode(errors="replace").rstrip()
        print(f"  FIL {name}")
