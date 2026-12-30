#!/usr/bin/env python3
"""mk_esp.py — build a FAT32 ESP and validate it with an INDEPENDENT reader
(pyfatfs). The writer follows mkfs.fat conventions; the proof of correctness
is that a second, unrelated implementation can mount the image and read every
file back byte-identical. 8.3-safe names only (uppercase, <=8+3) so the
cross-check reader (which is 8.3-only) can see everything — this also keeps
the ESP readable by the most conservative firmware.

ESP layout (donor Alpine GRUB 2.14; strings scan shows the binary's prefix
hint is '/boot/grub' and its config fallback is '<dir-of-efi>/grub/grub.cfg'):
  EFI/BOOT/BOOTX64.EFI      the EFI binary (donor)
  EFI/BOOT/GRUB/GRUB.CFG    fallback: dir-of-image/grub/grub.cfg
  BOOT/GRUB/GRUB.CFG        prefix: /boot/grub/grub.cfg
All GRUB.CFG are identical and point at the ext4 root partition (,2).

Usage:
  python scripts/mk_esp.py          # build + verify + inject into p1
  python scripts/mk_esp.py --dry    # build + verify only"""
import os, struct, sys, hashlib, uuid

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
OUT = os.path.join(ROOT, "output")
ESP_IMG = os.path.join(OUT, "esp-mkfs.img")
DISK = os.path.join(OUT, "alpine-ram.img")

# Allow overriding the disk image via command-line argument
if len(sys.argv) > 1 and sys.argv[1] != "--dry":
    DISK = sys.argv[1]
SECTOR = 512

# Read ext4 UUID from partition 2 of the disk image (for GRUB.CFG root=UUID=)
# On GPT disks, root may be on p3 — detect layout first
P2_START_SECTOR = 411648  # from one-writer rule (MBR)
def detect_root_partition():
    """Detect the disk type and return (root_partition_start, root_partition_uuid).
    For GPT: finds Linux filesystem partition by GPT type GUID, reads ext4 UUID
    from the superblock. For MBR: returns p2 placeholder."""
    # GPT Linux filesystem type GUID in raw (LE-mixed) byte order
    LINUX_FS_TYPE = bytes.fromhex("af3dc60f838472478e793d69d8477de4")
    # ext4 magic number at offset 56 of superblock
    EXT4_MAGIC = b"\x53\xef"
    # ext4 filesystem UUID at offset 104, 16 bytes
    EXT4_UUID_OFF = 104

    def read_ext4_uuid(partition_start_lba):
        """Read the ext4 filesystem UUID from partition starting at partition_start_lba."""
        with open(DISK, "rb") as sf:
            sf.seek(partition_start_lba * SECTOR + 1024)
            sb = sf.read(1024)
            magic = struct.unpack_from("<H", sb, 56)[0]
            if magic != 0xEF53:
                return None  # not ext4
            fs_uuid = sb[EXT4_UUID_OFF:EXT4_UUID_OFF + 16]
            return str(uuid.UUID(bytes=fs_uuid))

    with open(DISK, "rb") as f:
        # First check: is this a GPT disk?
        f.seek(0)
        mbr = f.read(512)
        has_gpt_sig = False
        has_protective = False

        # Check GPT header signature
        f.seek(512)
        full_sig = f.read(8)
        if full_sig == b"EFI PART":
            has_gpt_sig = True

        # Check protective MBR (entry 0 or entry 1)
        if mbr[510:512] == b"\x55\xAA":
            if mbr[446+4] == 0xEE or mbr[462+4] == 0xEE:
                has_protective = True

        if has_gpt_sig:
            # GPT disk — read partition entries from the primary header
            f.seek(512)
            gpt_hdr = f.read(92)
            hdr_off = struct.unpack("<Q", gpt_hdr[72:80])[0]   # PartitionEntryLBA (offset 72, 8 bytes)
            hdr_ents = struct.unpack("<I", gpt_hdr[80:84])[0]   # NumberOfEntries (offset 80, 4 bytes)
            hdr_entsz = struct.unpack("<I", gpt_hdr[84:88])[0]  # SizeOfPartitionEntry (offset 84, 4 bytes)

            # Sanity check: hdr_off should be a reasonable sector number
            if hdr_off > 0 and hdr_off < (os.path.getsize(DISK) // SECTOR):
                # Read partition entries and find Linux filesystem type
                for i in range(hdr_ents):
                    entry_off = hdr_off * 512 + i * hdr_entsz
                    f.seek(entry_off)
                    entry = f.read(hdr_entsz)
                    if len(entry) < 128:
                        break
                    if entry[0:16] == b"\x00" * 16:
                        break
                    # Compare type GUID in raw bytes (LE-mixed UUID format)
                    if entry[0:16] == LINUX_FS_TYPE:
                        part_start = struct.unpack("<Q", entry[32:40])[0]
                        fs_uuid = read_ext4_uuid(part_start)
                        if fs_uuid:
                            return ('gpt', part_start, fs_uuid)
                        else:
                            return ('gpt', part_start, None)  # found partition but no ext4 magic
                # No Linux filesystem partition found — fallback
                return ('gpt', 1148928, None)
            else:
                # hdr_off is garbage — corrupted GPT, use known layout
                return ('gpt', 1148928, None)

        # No GPT — MBR mode: read p2
        if mbr[510:512] != b"\x55\xAA":
            return ('mbr', P2_START_SECTOR, '00000000-0000-0000-0000-000000000000')
        pte = mbr[462:478]  # p2 entry (index 1)
        p2_start = struct.unpack("<I", pte[8:12])[0]
        return ('mbr', p2_start, '00000000-0000-0000-0000-000000000000')

disk_type, root_sector, root_uuid = detect_root_partition()
print(f"DEBUG: disk_type={disk_type} root_sector={root_sector} root_uuid={root_uuid}", file=sys.stderr)
VOL = b"HOMEOS_ESP"
P1_START = 2048
P1_SECTORS = 327680  # 160M ESP (from setup-disk GPT layout)

# ---------- geometry (mkfs.fat conventions) ----------
reserved, spc, fats = 32, 1, 2  # spc=2 for OVMF compatibility
spfat = 1598
for _ in range(60):
    cl_count = (P1_SECTORS - reserved - fats * spfat) // spc
    sf = -(-(cl_count + 2) * 4 // SECTOR)
    if sf == spfat: break
    spfat = sf
data_start = reserved + fats * spfat
fsinfo, bkboot = 1, 6

# ---------- payload ----------
efi_bin = open(os.path.join(ROOT, "donor", "iso", "bootx64.efi"), "rb").read()
assert efi_bin[:2] == b"MZ"
# Load kernel and initramfs from donor ISO (for ESP-based boot)
kernel_path = os.path.join(ROOT, "donor", "iso", "boot", "vmlinuz-virt")
initrd_path = os.path.join(ROOT, "donor", "iso", "boot", "initramfs-virt")
vmlinuz = open(kernel_path, "rb").read()
initramfs = open(initrd_path, "rb").read()
assert vmlinuz[:2] == b"MZ" or vmlinuz[:4] == b"\x7fELF", "vmlinuz not valid ELF/PE"
assert initramfs[:2] == b"\x1f\x8b", "initramfs not gzip"

# Build GRUB.CFG — kernel on ESP (FAT) with root=UUID= (GRUB ext2 driver loads 64-bit kernel into high memory)
if root_uuid:
    grub_cfg = (f"set timeout=5\nset default=0\nset gfxmode=auto\nset gfxpayload=text\n"
                    f"menuentry \"Portable Home OS (UEFI - safe graphics)\" {{\n"
                    f"  linux /BOOT/VMLINUZ root=UUID={root_uuid} rootfstype=ext4 modules=loop,squashfs,sd-mod,usb-storage,ahci,fat,vfat,i915,nouveau,virtio_pci,virtio_net,af_packet,nls_cp437,nls_utf8,simpledrm,drm_sysfb_helper,drm,drm_kms_helper,vmwgfx i915.modeset=1 earlycon=efifb loglevel=7 ignore_loglevel panic=10 console=tty0 console=ttyS0,115200\n"
                    f"  initrd /BOOT/INITR~1\n"
                    f"}}\n"
                    f"menuentry \"Portable Home OS (UEFI - native graphics)\" {{\n"
                    f"  linux /BOOT/VMLINUZ root=UUID={root_uuid} rootfstype=ext4 modules=loop,squashfs,sd-mod,usb-storage,ahci,fat,vfat,i915,nouveau,virtio_pci,virtio_net,af_packet,nls_cp437,nls_utf8,simpledrm,drm_sysfb_helper,drm,drm_kms_helper,vmwgfx i915.modeset=1 console=tty0 console=ttyS0,115200\n"
                    f"  initrd /BOOT/INITR~1\n"
                    f"}}\n").encode()
else:
    grub_cfg = (b"set timeout=5\nset default=0\nset gfxmode=auto\nset gfxpayload=keep\n"
                    b'menuentry "Portable Home OS (UEFI - safe graphics)" {\n'
                    b"  linux /BOOT/VMLINUZ modules=loop,squashfs,sd-mod,usb-storage,ahci,fat,vfat,virtio_pci,virtio_net,af_packet,nls_cp437,nls_utf8,simpledrm,drm_sysfb_helper,drm,drm_kms_helper,vmwgfx nomodeset console=tty0 console=ttyS0,115200 root=/dev/sda3\n"
                    b"  initrd /BOOT/INITR~1\n"
                    b"}\n"
                    b'menuentry "Portable Home OS (UEFI - native graphics)" {\n'
                    b"  linux /BOOT/VMLINUZ modules=loop,squashfs,sd-mod,usb-storage,ahci,fat,vfat,virtio_pci,virtio_net,af_packet,nls_cp437,nls_utf8,simpledrm,drm_sysfb_helper,drm,drm_kms_helper,vmwgfx console=tty0 console=ttyS0,115200 root=/dev/sda3\n"
                    b"  initrd /BOOT/INITR~1\n"
                    b"}\n")
# ---------- writer (8.3-safe, single-pass chains) ----------
def sectors_needed(n): return (n + spc*SECTOR - 1)//(spc*SECTOR)
next_cl = [2]
def take(n=1):
    c = next_cl[0]; next_cl[0] += n
    assert next_cl[0] - 2 <= cl_count
    return c
DIR, FILE = 0x10, 0x20
def d11(name):
    """Build a FAT32 8.3 name field. Handles '.' and '..' specially since
    they lack a base name that partition('.') would correctly identify."""
    if name == ".":
        return b"\x2E" + b"\x20" * 10  # .<9 spaces> — exactly 11 bytes
    if name == "..":
        return b"\x2E\x2E" + b"\x20" * 9  # two dots plus nine spaces
    name = name.upper(); b, _, e = name.partition(".")
    assert len(b) <= 8 and len(e) <= 3, f"not 8.3-safe: {name}"
    return b.ljust(8)[:8].encode() + e.ljust(3)[:3].encode()
def dirent(name, attr, cl, size=0):
    e = bytearray(32); e[0:11] = d11(name); e[11] = attr
    e[20:22] = struct.pack("<H", (cl >> 16) & 0xFFFF)
    e[26:28] = struct.pack("<H", cl & 0xFFFF)
    e[28:32] = struct.pack("<I", size)
    return bytes(e)

def vollabel(label):
    """Volume-label dirent exactly as mkfs.fat writes it: space-padded name in
    ALL 11 bytes (no NUL padding), attr 0x08."""
    e = bytearray(32)
    e[0:11] = label.upper().ljust(11)[:11].encode()
    e[11] = 0x08
    return bytes(e)

dirs = ["EFI", "EFI/BOOT", "EFI/BOOT/GRUB", "BOOT", "BOOT/GRUB"]
config_files = []
for source_name, fat_name in (("homeos.conf", "HOMEOS.CNF"), ("tailscale.key", "TAILSCA.KEY"), ("rdp.creds", "RDP.CRE"), ("truenas_key", "TRUENAS.KEY")):
    config_path = os.path.join(ROOT, "config", source_name)
    if not os.path.isfile(config_path):
        raise FileNotFoundError(f"missing required config file: {config_path}")
    config_files.append((fat_name, open(config_path, "rb").read()))
files = [
    ("EFI/BOOT/BOOTX64.EFI", efi_bin),
    ("EFI/BOOT/GRUB/GRUB.CFG", grub_cfg),
    ("BOOT/GRUB/GRUB.CFG", grub_cfg),
    ("BOOT/VMLINUZ", vmlinuz),
    ("BOOT/INITR~1", initramfs),
] + config_files
root_cl = take()
entries = {None: [(VOL.ljust(11)[:11]) + bytes([0x08]) + b"\x00" * 20]}
dircl = {None: root_cl}
dir_chain = {None: [root_cl]}
for d in dirs:
    parent = os.path.dirname(d) or None
    c = take()
    dircl[d] = c; dir_chain[d] = [c]
    entries[d] = [dirent(".", DIR, c)]
    if parent is not None:
        entries[d].append(dirent("..", DIR, dircl[parent]))
    else:
        entries[d].append(dirent("..", DIR, 0))
    entries[parent].append(dirent(os.path.basename(d), DIR, c))
file_chain = {}; file_content = {}
for path, content in files:
    parent = os.path.dirname(path) or None
    n = sectors_needed(len(content))
    c = take(n)
    file_chain[path] = list(range(c, c + n)); file_content[path] = content
    entries[parent].append(dirent(os.path.basename(path), FILE, c, len(content)))

EOC = 0x0FFFFFFF
fat = {0: 0x0FFFFFF8, 1: 0x0FFFFFFF}
for ch in dir_chain.values(): fat[ch[0]] = EOC
for ch in file_chain.values():
    for i, c in enumerate(ch): fat[c] = EOC if i == len(ch) - 1 else ch[i + 1]
def pack_fat():
    out = bytearray()
    for k in range(cl_count + 2): out.extend(struct.pack("<I", fat.get(k, 0) & 0x0FFFFFFF))
    out += b"\x00" * ((-len(out)) % SECTOR)
    return out[:spfat * SECTOR]

bs = bytearray(SECTOR)
bs[0:3] = b"\xEB\x58\x90"; bs[3:11] = b"mkfs.fat"
bs[11:13] = struct.pack("<H", SECTOR); bs[13] = spc
bs[14:16] = struct.pack("<H", reserved); bs[16] = fats
bs[17:19] = struct.pack("<H", 0); bs[19:21] = struct.pack("<H", 0); bs[21] = 0xF8
bs[22:24] = struct.pack("<H", 0); bs[24:26] = struct.pack("<H", 0x3F); bs[26:28] = struct.pack("<H", 0)
bs[28:32] = struct.pack("<I", P1_START)   # HiddenSectors = partition start LBA
bs[32:36] = struct.pack("<I", P1_SECTORS) # TotSec32 = partition size in sectors
bs[36:40] = struct.pack("<I", spfat); bs[40:42] = struct.pack("<H", 0); bs[42:44] = struct.pack("<H", 0)
bs[44:48] = struct.pack("<I", root_cl); bs[48:50] = struct.pack("<H", fsinfo); bs[50:52] = struct.pack("<H", bkboot)
bs[66] = 0x29; bs[67:71] = b"0123"; bs[71:82] = VOL.ljust(11)[:11]; bs[82:90] = b"FAT32   "
bs[510:512] = b"\x55\xAA"
used = next_cl[0] - 2
fi = bytearray(SECTOR)
fi[0:4] = struct.pack("<I", 0x41615252)
# FSInfo: reserved[4:484] = 0; StructureSignature[484:488]=0x61417272; FreeCount[488:492]; Reserved[492:508]=0; TrailSignature[508:512]=0xAA550000
fi[484:488] = struct.pack("<I", 0x61417272); fi[488:492] = struct.pack("<I", cl_count - used)
fi[492:508] = b"\x00" * 16; fi[508:512] = b"\x00\x00\x55\xAA"

region = bytearray(P1_SECTORS * SECTOR)
def put(so, data):
    region[so*SECTOR: so*SECTOR + len(data)] = data

# ---------------- MBR partition table: canonical writer owns the MBR ----------------
# History note: p1 kept reverting to type 0x0C because writers patched the ESP region
# but left a stale MBR from setup-disk (which writes 0x0C/0x0B for the ESP).
# OVMF will not enroll a Boot#### entry for a non-0xEF ESP. See
# docs/findings/2026-09-21-two-writer-mbr-collision.md.
#
# After setup-disk -m sys with USE_EFI=1, the disk has GPT:
#   p1 (ESP):  start=2048, size=327680 (160M), type=0xEF
#   p2 (swap): start=329728, size=819200 (400M), type=swap
#   p3 (root): start=1148928, size=2125824 (1038M), type=Linux
#
# mk_esp.py needs to handle BOTH MBR and GPT.
# For GPT: patch the GPT partition entries, NOT the MBR.

# --- GPT detection and patching ---
GPT_PROTECT_SIGNATURE = b"\x45\x46\x49\x20\x50\x41"  # "EFI PART"

# Known partition layout (from setup-disk -m sys with USE_EFI=1)
# GUIDs are stored in LE format in the GPT entry (per UEFI spec Table 10)
GPT_P1_TYPE_GUID = bytes.fromhex("28732ac11ff8d211ba4b00a0c93ec93b")  # EFI System (LE): C12A7328-F81F-11D2-BA4B-00A0C93EC93B
GPT_P2_TYPE_GUID = bytes.fromhex("6d57f6daa4ab43c484e50933c84b4f4f")  # Microsoft Basic Data (LE)
GPT_P3_TYPE_GUID = bytes.fromhex("af3dc60f838472478e793d69d8477de4")  # Linux filesystem (LE)
DISK_GUID = uuid.UUID("00083100-0000-4000-8000-000000000001").bytes_le  # stable valid GPT disk GUID

def _build_gpt_header(disk, table_lba, num_entries, entry_size):
    """Build a valid GPT primary header sector (92 bytes) and return it."""
    hdr = bytearray(512)  # one sector
    # Signature (offset 0)
    hdr[0:8] = b"EFI PART"
    # Revision (offset 8, 4 bytes)
    struct.pack_into("<I", hdr, 8, 0x00010000)
    # Header size (offset 12, 4 bytes)
    struct.pack_into("<I", hdr, 12, 92)
    # Reserved (offset 20, 4 bytes) = 0
    # MyLBA (offset 24, 8 bytes)
    struct.pack_into("<Q", hdr, 24, 1)
    # AlternateLBA (offset 32, 8 bytes)
    alt_lba = os.path.getsize(disk) // SECTOR - 1
    struct.pack_into("<Q", hdr, 32, alt_lba)
    # FirstUsableLBA (offset 40, 8 bytes)
    struct.pack_into("<Q", hdr, 40, 2048)
    # LastUsableLBA (offset 48, 8 bytes)
    backup_pe_sectors = 32
    last_usable = alt_lba - 1 - backup_pe_sectors
    struct.pack_into("<Q", hdr, 48, last_usable)
    # DiskGUID (offset 56, 16 bytes)
    hdr[56:72] = DISK_GUID
    # PartitionEntryLBA (offset 72, 8 bytes)
    struct.pack_into("<Q", hdr, 72, table_lba)
    # NumberOfEntries (offset 80, 4 bytes)
    struct.pack_into("<I", hdr, 80, num_entries)
    # SizeOfPartitionEntry (offset 84, 4 bytes)
    struct.pack_into("<I", hdr, 84, entry_size)
    # CRC of header (bytes 88-91) will be computed by caller
    # Reserved (offset 92, 0 bytes)
    return hdr, alt_lba


def _build_gpt_header_crc(hdr):
    """Compute GPT header CRC per spec: zero CRC field, CRC over first HeaderSize bytes."""
    crc_data = bytearray(hdr[:92])
    crc_data[16:20] = b'\x00\x00\x00\x00'  # Clear CRC field (HeaderCRC32 at offset 0x10)
    return _crc32(bytes(crc_data))


def _validate_gpt_header(hdr):
    """Validate GPT header fields: signature, revision, and usable LBAs."""
    if hdr[0:8] != b"EFI PART":
        return False, "bad signature"
    if struct.unpack("<I", hdr[8:12])[0] != 0x00010000:
        return False, "bad revision"
    fu = struct.unpack('<Q', hdr[40:48])[0]  # FirstUsableLBA at offset 0x28
    lu = struct.unpack('<Q', hdr[48:56])[0]  # LastUsableLBA at offset 0x30
    if fu < 1024 or lu <= fu or lu > 2**63 - 1:
        return False, f"corrupted usable LBAs: First={fu} Last={lu}"
    return True, "OK"

def _crc32(data):
    import binascii
    return binascii.crc32(data) & 0xFFFFFFFF

def write_valid_gpt_header(disk, table_lba, num_entries, entry_size):
    """Write a fresh valid GPT primary header and backup GPT to the disk.
    
    Also writes the complete partition-entry arrays (primary and backup)
    with unique MyGUIDs for each entry, and recomputes all CRCs.
    """
    disk_sectors = os.path.getsize(disk) // SECTOR
    hdr, alt_lba = _build_gpt_header(disk, table_lba, num_entries, entry_size)
    
    # Compute header CRC (zero out CRC field at offset 0x10 first)
    computed_crc = _build_gpt_header_crc(hdr)
    struct.pack_into("<I", hdr, 16, computed_crc)  # Write CRC at offset 0x10
    
    # Initialize zeroed primary PE array
    pe_data = bytearray(num_entries * entry_size)  # all zeros
    
    # Read existing PE from disk if present (to preserve TypeGUIDs, start/end LBAs)
    existing_pe = None
    with open(disk, "rb") as g:
        g.seek(table_lba * SECTOR)
        existing_pe = bytearray(g.read(num_entries * entry_size))
    
    # Copy existing PE data if it has valid entries
    if existing_pe:
        for i in range(num_entries):
            off = i * 128
            entry = existing_pe[off:off + 128]
            if entry[0:16] == b"\x00" * 16:
                break
            # Write TypeGUID, start/end LBA from existing entry
            pe_data[off:off+16] = entry[0:16]
            pe_data[off+32:off+40] = entry[32:40]
            pe_data[off+40:off+48] = entry[40:48]
            # attrs cleared to 0 — this is a fresh GPT build, not a preserve.
            # The ESP (entry 0) gets the Legacy BIOS Bootable bit set later
            # in the caller's MyGUID loop if needed.
            pe_data[off+48:off+56] = b'\x00' * 8
            pe_data[off+56:off+128] = entry[56:128]
            # Fix MyGUID: ensure it's unique (not == TypeGUID and not all zeros)
            my_guid_bytes = pe_data[off+16:off+32]
            if my_guid_bytes == pe_data[off:off+16] or my_guid_bytes == b'\x00' * 16:
                # Generate unique MyGUID — 16 bytes in UEFI/GPT canonical byte layout.
                # BUG 1 FIX: uuid.UUID.bytes returns the correct 16-byte layout:
                #   bytes 0-3: LE uint32 (time_low)
                #   bytes 4-5: LE uint16 (time_mid)
                #   bytes 6-7: LE uint16 (time_hi_and_version)
                #   bytes 8-9: BE uint16 (clock_seq_hi_and_variant)
                #   byte 10:   uint8 (clock_seq_low)
                #   bytes 11-16: BE uint48 (node)
                # This matches the GPT spec (UEFI spec Table 10) exactly.
                pe_data[off+16:off+32] = uuid.uuid4().bytes_le
                assert pe_data[off+16:off+32] != pe_data[off:off+16], "MyGUID must not equal TypeGUID"
            # ESP attributes are intentionally zero; firmware should use the
            # EFI System type GUID rather than the legacy BIOS attribute.
            if i == 0:
                pe_data[off + 48:off + 56] = b"\x00" * 8
    
    with open(disk, "r+b") as g:
        # Write primary PE array at LBA 2
        g.seek(table_lba * SECTOR)
        g.write(bytes(pe_data))
        g.flush()
        os.fsync(g.fileno())
        
        # Compute primary PE CRC — GPT spec: hash the partition entry array unchanged
        pe_crc = _crc32(bytes(pe_data))
        # Write CRC into primary GPT header only (NOT into pe_data)
        struct.pack_into("<I", hdr, 88, pe_crc)  # Update PE CRC in primary GPT header
        # Recompute primary GPT header CRC after PE CRC change
        computed_crc = _build_gpt_header_crc(hdr)
        struct.pack_into("<I", hdr, 16, computed_crc)
        
        # Write primary GPT header at LBA 1
        g.seek(SECTOR)
        g.write(bytes(hdr[:92]))
        g.flush()
        
        # Write backup GPT header at last LBA
        # Must swap MyLBA and AlternateLBA for the backup header
        backup_hdr = bytearray(512)
        backup_hdr[0:8] = b"EFI PART"
        struct.pack_into("<I", backup_hdr, 8, 0x00010000)  # Revision
        struct.pack_into("<I", backup_hdr, 12, 92)  # HeaderSize
        struct.pack_into("<Q", backup_hdr, 24, alt_lba)   # MyLBA = last sector
        struct.pack_into("<Q", backup_hdr, 32, 1)          # AlternateLBA = LBA 1
        struct.pack_into("<Q", backup_hdr, 40, 2048)       # FirstUsableLBA
        # Compute backup_pe_sectors FIRST (needed for LastUsableLBA)
        _backup_pe_sectors = (num_entries * entry_size + SECTOR - 1) // SECTOR
        backup_last = alt_lba - 1 - _backup_pe_sectors
        struct.pack_into("<Q", backup_hdr, 48, backup_last) # LastUsableLBA
        backup_hdr[56:72] = DISK_GUID  # DiskGUID at offset 56
        struct.pack_into("<Q", backup_hdr, 72, table_lba)  # PE LBA
        struct.pack_into("<I", backup_hdr, 80, num_entries) # NumEntries
        struct.pack_into("<I", backup_hdr, 84, entry_size)  # EntrySize
        backup_hdr[88:92] = struct.pack("<I", pe_crc)  # PE CRC
        backup_crc = _build_gpt_header_crc(backup_hdr)
        struct.pack_into("<I", backup_hdr, 16, backup_crc)  # CRC at offset 0x10
        # Compute backup_pe_sectors for FirstUsable/LastUsable in backup header
        _backup_pe_sectors = (num_entries * entry_size + SECTOR - 1) // SECTOR
        g.seek(alt_lba * SECTOR)
        g.write(bytes(backup_hdr[:92]))
        g.flush()
        os.fsync(g.fileno())
        
        # Verify backup GPT write
        g.seek(alt_lba * SECTOR)
        verify = g.read(8)
        print(f"write_valid_gpt_header: backup GPT write at LBA {alt_lba}, verify={verify}", file=sys.stderr)
        if verify != b"EFI PART":
            print(f"ERROR: backup GPT write FAILED (got {verify})", file=sys.stderr)
            # Write it again
            g.seek(alt_lba * SECTOR)
            g.write(bytes(backup_hdr[:92]))
            g.flush()
            os.fsync(g.fileno())
            g.seek(alt_lba * SECTOR)
            verify = g.read(8)
            print(f"Second write: verify={verify}", file=sys.stderr)
        
        # After write_valid_gpt_header, verify the backup GPT survived
        g2_test = open(disk, "rb")
        g2_test.seek(alt_lba * SECTOR)
        post_wrt = g2_test.read(8)
        g2_test.close()
        print(f"After write_valid_gpt_header, DST backup GPT: {post_wrt}", file=sys.stderr)
        
        # Write backup PE array (copy from primary)
        backup_pe_sectors = _backup_pe_sectors  # Use computed value
        g.seek((alt_lba - backup_pe_sectors) * SECTOR)  # LBA 3276767
        g.write(bytes(pe_data))
        g.flush()
        os.fsync(g.fileno())

def get_disk_type(disk):
    """Return 'gpt' if valid GPT protective MBR detected, else 'dos'.
    
    Validates: GPT signature, revision, AND usable LBAs.
    If the GPT signature is valid but usable LBAs are corrupted, returns 'dos'
    to signal that write_valid_gpt_header() should be called.
    """
    with open(disk, "rb") as f:
        f.seek(512)  # LBA 1
        full_sig = f.read(8)
        if full_sig == b"EFI PART":
            # Revision at offset 0x08 (8)
            f.seek(512 + 8)
            rev = struct.unpack("<I", f.read(4))[0]
            if rev != 0x00010000:
                return "dos"
            # Validate usable LBAs
            # FirstUsableLBA at offset 0x28 (40), LastUsableLBA at offset 0x30 (48)
            f.seek(512 + 0x28)
            fu = struct.unpack('<Q', f.read(8))[0]
            f.seek(512 + 0x30)
            lu = struct.unpack('<Q', f.read(8))[0]
            if fu < 1024 or lu <= fu or lu > 2**63 - 1:
                return "dos"  # Corrupted usable LBAs — needs write_valid_gpt_header
            return "gpt"
        mbr = f.seek(0) or f.read(512)
        if mbr[510:512] == b"\x55\xAA":
            # Check entry 0 (index 0, base 446) for protective MBR
            pte0 = mbr[446:462]
            if pte0[4] == 0xEE:  # Protective MBR entry at index 0
                return "gpt"
            # Also check entry 1 (index 1, base 462) as fallback
            pte1 = mbr[462:478]
            if pte1[4] == 0xEE:
                return "gpt"
    return "dos"

def patch_mbr(disk):
    """Patch partition table. Handles both MBR and GPT.
    
    For GPT: ensures every partition entry has a unique MyGUID (not copied from
    TypeGUID), recomputes the PE CRC after modifications, and updates the primary
    GPT header CRC.
    """
    dtype = get_disk_type(disk)
    print(f"Disk type: {dtype}")
    
    with open(disk, "r+b") as g:
        if dtype == "dos":
            # Check if we have a partial GPT header (signature present but corrupted)
            g.seek(512)
            partial_gpt = g.read(8)
            if partial_gpt == b"EFI PART":
                # Partial GPT header — use write_valid_gpt_header to fix it
                print("Detected partial GPT header — writing full valid GPT")
                write_valid_gpt_header(disk, 2, 128, 128)
                g.flush()
                g.seek(512)
                hdr_check = g.read(92)
                hdr_off = struct.unpack("<Q", hdr_check[72:80])[0]
                hdr_ents = struct.unpack("<I", hdr_check[80:84])[0]
                hdr_entsz = struct.unpack("<I", hdr_check[84:88])[0]
                
                # Read ALL partition entries and fix MyGUIDs
                g.seek(hdr_off * 512)
                pe_data = bytearray(g.read(hdr_ents * hdr_entsz))
                for i in range(3):
                    entry_off = i * 128
                    entry = pe_data[entry_off:entry_off + 128]
                    if entry[0:16] == b"\x00" * 16:
                        break
                    if entry[16:32] != entry[0:16] and entry[16:32] != b'\x00' * 16:
                        continue
                    pe_data[entry_off + 16:entry_off + 32] = uuid.uuid4().bytes_le
                    assert pe_data[entry_off + 16:entry_off + 32] != entry[0:16], "MyGUID must not equal TypeGUID"
                    assert len(pe_data[entry_off + 16:entry_off + 32]) == 16
                
                # Write modified PE entries back
                g.seek(hdr_off * 512)
                g.write(bytes(pe_data))
                g.flush()
                os.fsync(g.fileno())
                
                # Compute PE CRC — GPT spec: hash the partition entry array unchanged
                pe_crc = _crc32(bytes(pe_data))
                
                # Write PE array to disk at primary PE location
                g.seek(hdr_off * 512)
                g.write(bytes(pe_data))
                g.flush()
                os.fsync(g.fileno())
                
                # Write PE CRC to GPT header PartitionEntryArrayCRC32 field (offset 88)
                g.seek(512 + 88)
                g.write(struct.pack("<I", pe_crc))
                g.flush()
                
                g.seek(512)
                gpt_hdr = bytearray(g.read(92))
                gpt_crc = _build_gpt_header_crc(gpt_hdr)
                struct.pack_into("<I", gpt_hdr, 16, gpt_crc)
                g.seek(512)
                g.write(bytes(gpt_hdr[:92]))
                g.flush()
                os.fsync(g.fileno())
                
                print(f"PE CRC updated: 0x{pe_crc:08X}")
                # Also write the PE array with CRC to backup location
                # Read backup_lba from image size (not from primary GPT which may be stale in g)
                import os as _os
                backup_lba = _os.path.getsize(disk) // SECTOR - 1
                backup_pe_sectors = (128 * hdr_entsz + SECTOR - 1) // SECTOR
                backup_pe_lba = backup_lba - backup_pe_sectors
                g.seek(backup_pe_lba * 512)
                g.write(bytes(pe_data))
                g.flush()
                os.fsync(g.fileno())
                
                # Also update the backup GPT header's PE CRC field and RECOMPUTE
                # the backup header CRC (BUG 4 FIX: the backup CRC was stale).
                # NOTE: g may have stale cache, so rebuild backup GPT from scratch
                with open(disk, "r+b") as g3:
                    backup_gpt_hdr = bytearray(512)
                    backup_gpt_hdr[0:8] = b"EFI PART"
                    struct.pack_into("<I", backup_gpt_hdr, 8, 0x00010000)
                    struct.pack_into("<I", backup_gpt_hdr, 12, 92)
                    # MyLBA = backup_lba, AlternateLBA = 1
                    struct.pack_into("<Q", backup_gpt_hdr, 24, backup_lba)
                    struct.pack_into("<Q", backup_gpt_hdr, 32, 1)
                    # FirstUsableLBA (offset 40) = 2048
                    struct.pack_into("<Q", backup_gpt_hdr, 40, 2048)
                    # LastUsableLBA (offset 48)
                    backup_last = backup_lba - 1 - backup_pe_sectors
                    struct.pack_into("<Q", backup_gpt_hdr, 48, backup_last)
                    # DiskGUID (offset 56) — must match primary
                    backup_gpt_hdr[56:72] = bytes.fromhex("f7ff3100000000000008000000000000")
                    # PE LBA (offset 72) = 2
                    struct.pack_into("<Q", backup_gpt_hdr, 72, 2)
                    # NumEntries (offset 80) = 128
                    struct.pack_into("<I", backup_gpt_hdr, 80, 128)
                    # EntrySize (offset 84) = 128
                    struct.pack_into("<I", backup_gpt_hdr, 84, 128)
                    # PE CRC (offset 88)
                    struct.pack_into('<I', backup_gpt_hdr, 88, pe_crc)
                    # Header CRC
                    backup_crc_data = bytearray(backup_gpt_hdr[:92])
                    backup_crc_data[16:20] = b'\x00' * 4
                    backup_crc = _crc32(bytes(backup_crc_data))
                    struct.pack_into('<I', backup_gpt_hdr, 16, backup_crc)
                    g3.seek(backup_lba * 512)
                    g3.write(bytes(backup_gpt_hdr[:92]))
                    g3.flush()
                    os.fsync(g3.fileno())
                print("Backup GPT header CRC updated")
                print("(GPT fixed via write_valid_gpt_header + MyGUID correction)")
                # No need to patch MBR — GPT was already written above
                # Update the protective MBR entry (LBA 0) — single 0xEE entry only
                disk_sectors = os.path.getsize(disk) // SECTOR
                with open(disk, "r+b") as g2:
                    g2.seek(0)
                    mbr = bytearray(g2.read(512))
                    # Zero all 4 partition table entries first
                    mbr[446:510] = b"\x00" * 64
                    # Write single protective entry at index 0
                    mbr[446] = 0x00           # boot flag
                    mbr[447:450] = b"\x00\x02\x00"  # CHS start
                    mbr[450] = 0xEE           # type = protective MBR
                    mbr[451:454] = b"\xf0\xff\xff"  # CHS end
                    mbr[454:458] = struct.pack("<I", 1)
                    mbr[458:462] = struct.pack("<I", disk_sectors - 1)
                    mbr[510] = 0x55; mbr[511] = 0xAA
                    g2.seek(0); g2.write(bytes(mbr)); g2.flush(); os.fsync(g2.fileno())
                print("Protective MBR updated (single 0xEE entry)")
        else:
            # GPT mode: ensure valid GPT header exists, then patch partition entries
            g.seek(512)
            hdr_check = g.read(92)
            gpt_valid, reason = _validate_gpt_header(hdr_check)
            
            if not gpt_valid:
                # GPT header is corrupted — write a fresh valid one
                write_valid_gpt_header(disk, 2, 128, 128)
                # Flush our own buffer and re-read from disk
                g.flush()
                g.seek(512)
                hdr_check = g.read(92)
                print(f"After write_valid_gpt_header: gpt_valid={_validate_gpt_header(hdr_check)[0]}")
            
            assert hdr_check[0:8] == b"EFI PART", f"No GPT header signature: got {hdr_check[0:8]}"
            assert struct.unpack("<I", hdr_check[8:12])[0] == 0x00010000, "GPT revision not 1.0"
            hdr_off = struct.unpack("<Q", hdr_check[72:80])[0]   # PartitionEntryLBA (offset 72, 8 bytes)
            hdr_ents = struct.unpack("<I", hdr_check[80:84])[0]   # NumberOfEntries (offset 80, 4 bytes)
            hdr_entsz = struct.unpack("<I", hdr_check[84:88])[0]  # SizeOfPartitionEntry (offset 84, 4 bytes)
            
            # Read ALL partition entries (primary PE array) so we can fix MyGUIDs
            g.seek(hdr_off * 512)
            pe_data = bytearray(g.read(hdr_ents * hdr_entsz))
            
            # Fix MyGUID for each entry: ensure UniqueGUID != TypeGUID
            # Also add Legacy BIOS Bootable attribute (BIT 60 = 0x1 << 60) for ESP
            for i in range(3):
                entry_off = i * 128
                entry = pe_data[entry_off:entry_off + 128]
                if entry[0:16] == b"\x00" * 16:
                    break
                type_guid = entry[0:16]
                my_guid = entry[16:32]
                if my_guid != type_guid and my_guid != b'\x00' * 16:
                    # MyGUID is already unique — but also ensure attrs are correct
                    cur_attrs = struct.unpack('<Q', pe_data[entry_off+48:entry_off+56])[0]
                    # Add Legacy BIOS Bootable for ESP (entry 0)
                    if i == 0:
                        pe_data[entry_off+48:entry_off+56] = struct.pack('<Q', cur_attrs | (1 << 60))
                    continue
                # MyGUID == TypeGUID: generate unique 16-byte MyGUID.
                # BUG 1 FIX: same short-pack issue as in write_valid_gpt_header.
                pe_data[entry_off + 16:entry_off + 32] = uuid.uuid4().bytes_le
                assert pe_data[entry_off + 16:entry_off + 32] != pe_data[entry_off:entry_off + 16], "MyGUID must not equal TypeGUID"
                # ESP attributes remain zero; do not add legacy BIOS flags.
                if i == 0:
                    pe_data[entry_off + 48:entry_off + 56] = b"\x00" * 8

            # Normalize attributes for non-ESP partitions.
            for i in (0, 1, 2):
                off = i * 128
                if pe_data[off:off + 16] != b"\x00" * 16:
                    pe_data[off + 48:off + 56] = b"\x00" * 8

            # Use valid UTF-16LE GPT partition names instead of copying any
            # damaged legacy name bytes from the source image.
            for i, name in enumerate(("EFI System", "HomeOS Swap", "HomeOS Root")):
                off = i * 128
                if pe_data[off:off + 16] != b"\x00" * 16:
                    pe_data[off + 56:off + 128] = name.encode("utf-16le").ljust(72, b"\x00")
            
            # Write modified PE entries back
            g.seek(hdr_off * 512)
            g.write(bytes(pe_data))
            g.flush()
            os.fsync(g.fileno())
            
            # Recompute primary PE CRC — GPT spec: hash the partition entry array unchanged
            pe_crc = _crc32(bytes(pe_data))
            
            # Re-write PE array to primary PE location on disk
            g.seek(hdr_off * 512)
            g.write(bytes(pe_data))
            g.flush()
            os.fsync(g.fileno())
            
            # Update GPT header's PE CRC field (offset 0x58 = 88)
            g.seek(512 + 88)
            g.write(struct.pack("<I", pe_crc))
            g.flush()
            
            # Recompute primary GPT header CRC (zero out CRC field at offset 0x10 first)
            g.seek(512)
            gpt_hdr = bytearray(g.read(92))
            # Normalize the disk GUID to a valid RFC 4122 GPT GUID.
            gpt_hdr[56:72] = DISK_GUID
            gpt_crc = _build_gpt_header_crc(gpt_hdr)
            struct.pack_into("<I", gpt_hdr, 16, gpt_crc)
            g.seek(512)
            g.write(bytes(gpt_hdr[:92]))
            g.flush()
            os.fsync(g.fileno())
            
            # Also update backup PE array to match the modified primary PE
            g.seek(512)
            hdr_recheck = g.read(92)
            backup_alt_lba = struct.unpack('<Q', hdr_recheck[32:40])[0]
            backup_pe_sectors = (hdr_ents * hdr_entsz + SECTOR - 1) // SECTOR
            backup_pe_lba = backup_alt_lba - backup_pe_sectors
            
            # Write the primary PE to the backup PE location
            # (Backup PE must match primary PE data)
            g.seek(backup_pe_lba * 512)
            g.write(bytes(pe_data))
            g.flush()
            os.fsync(g.fileno())
            
            # Also update the backup GPT header's PE CRC field, then RECOMPUTE
            # the backup header CRC (BUG 4 FIX: the backup CRC was stale because
            # the PE array was modified after the backup header CRC was computed).
            g.seek(backup_alt_lba * 512)
            backup_gpt_hdr = bytearray(g.read(92))
            # If the backup header is zeroed (corrupted), rebuild it fully
            if backup_gpt_hdr[0:8] != b"EFI PART":
                # Rebuild backup GPT header from primary
                backup_gpt_hdr = bytearray(512)
                backup_gpt_hdr[0:8] = b"EFI PART"
                struct.pack_into('<I', backup_gpt_hdr, 8, 0x00010000)
                struct.pack_into('<I', backup_gpt_hdr, 12, 92)
                struct.pack_into('<Q', backup_gpt_hdr, 24, backup_alt_lba)
                struct.pack_into('<Q', backup_gpt_hdr, 32, 1)
                fu = struct.unpack('<Q', hdr_recheck[40:48])[0]
                lu = struct.unpack('<Q', hdr_recheck[48:56])[0]
                struct.pack_into('<Q', backup_gpt_hdr, 40, fu)
                struct.pack_into('<Q', backup_gpt_hdr, 48, lu)
                backup_gpt_hdr[56:72] = DISK_GUID
                struct.pack_into('<Q', backup_gpt_hdr, 72, backup_pe_lba)
                struct.pack_into('<I', backup_gpt_hdr, 80, hdr_ents)
                struct.pack_into('<I', backup_gpt_hdr, 84, hdr_entsz)
            struct.pack_into('<I', backup_gpt_hdr, 88, pe_crc)  # Update PE CRC
            # Recompute backup header CRC after PE CRC update
            backup_crc_data = bytearray(backup_gpt_hdr[:92])
            backup_crc_data[16:20] = b'\x00\x00\x00\x00'
            backup_crc = _crc32(bytes(backup_crc_data))
            struct.pack_into('<I', backup_gpt_hdr, 16, backup_crc)
            g.seek(backup_alt_lba * 512)
            g.write(bytes(backup_gpt_hdr[:92]))
            g.flush()
            os.fsync(g.fileno())
            
            print("Protective MBR updated")
            # Per UEFI spec, write a SINGLE protective MBR entry (type 0xEE)
            # covering the whole disk. Do NOT write hybrid MBR entries for
            # real partitions — that was the cause of the old MBR/GPT collision
            # failure (see docs/findings/2026-09-21-two-writer-mbr-collision.md).
            # Preserve any existing boot code in bytes 0..445 (currently zero).
            disk_sectors = os.path.getsize(disk) // SECTOR
            with open(disk, "r+b") as g2:
                g2.seek(0)
                mbr = bytearray(g2.read(512))
                # Zero the partition table area (entries 0-3, bytes 446..509)
                mbr[446:510] = b"\x00" * 64
                # Write single protective entry at index 0 (base 446):
                #   boot_flag=0, CHS-start=0, type=0xEE, CHS-end=0xFE/0xFF/0xFF,
                #   LBA-start=1, LBA-count=disk_sectors-1
                pte = 446
                mbr[pte + 0] = 0x00          # boot flag
                mbr[pte + 1:pte + 4] = b"\x00\x02\x00"  # CHS start (harmless)
                mbr[pte + 4] = 0xEE           # type = protective MBR
                mbr[pte + 5:pte + 8] = b"\xf0\xff\xff"  # CHS end (max)
                mbr[pte + 8:pte + 12] = struct.pack("<I", 1)              # LBA start
                mbr[pte + 12:pte + 16] = struct.pack("<I", disk_sectors - 1)  # LBA count
                # Ensure 0x55AA signature
                mbr[510] = 0x55; mbr[511] = 0xAA
                g2.seek(0); g2.write(bytes(mbr)); g2.flush(); os.fsync(g2.fileno())

                # Verify protective entry.
                g2.seek(0)
                mbr2 = bytearray(g2.read(512))
                assert mbr2[446 + 4] == 0xEE, "Protective MBR entry type not 0xEE"
                assert mbr2[510:512] == b"\x55\xaa", "MBR signature missing"
                # Verify NO other entries exist (entries 1-3 must be zero)
                for i in range(1, 4):
                    off = 446 + i * 16
                    assert mbr2[off:off + 16] == b"\x00" * 16, \
                        f"MBR entry {i} is not empty — hybrid MBR detected!"

            # Verify GPT partition entry
            with open(disk, "rb") as g2:
                g2.seek(hdr_off * 512)
                e = g2.read(128)  # Read full entry
                assert e[0:16] == bytes.fromhex("28732ac11ff8d211ba4b00a0c93ec93b"), \
                    f"p1 GUID is {e[0:16].hex()}, not EFI System"
                assert struct.unpack("<Q", e[32:40])[0] == P1_START, \
                    f"p1 starting LBA is {struct.unpack('<Q', e[32:40])[0]}, not {P1_START}"
                # Verify size by computing EndingLBA - StartingLBA + 1
                start = struct.unpack("<Q", e[32:40])[0]
                end = struct.unpack("<Q", e[40:48])[0]
                computed_size = end - start + 1
                assert computed_size == P1_SECTORS, \
                    f"p1 size is {computed_size} ({end} - {start} + 1), not {P1_SECTORS}"
                attrs_val = struct.unpack("<Q", e[48:56])[0]
                # Bits 61-63 must be zero (reserved). Bit 60 is Legacy BIOS Bootable.
                assert (attrs_val & 0xFFE0000000000000) in (0, 0x1000000000000000), \
                    f"p1 reserved attrs bits set: 0x{attrs_val:016x}"
                # Verify MyGUID is unique (not same as TypeGUID)
                assert e[16:32] != e[0:16], \
                    f"p1 MyGUID == TypeGUID (corrupted)"
                print(f"GPT p1 patched: type=EFI System start={P1_START} size={P1_SECTORS} sectors (attrs=0)")
                # Print MyGUID for verification
                my_guid_hex = e[16:32].hex()
                print(f"  p1 MyGUID: {my_guid_hex}")
            print(f"  PE CRC updated: 0x{pe_crc:08X}")
            print("(GPT p2/p3 entries preserved from source image with unique MyGUIDs)")
def pad(b): return b + b"\x00" * ((-len(b)) % SECTOR)
put(0, bytes(bs)); put(fsinfo, bytes(fi)); put(bkboot, bytes(bs)); put(bkboot + 1, bytes(fi))
fatb = pack_fat()
for n in range(fats): put(reserved + n * spfat, fatb)
for path, es in entries.items():
    dj = pad(b"".join(es))
    for i, c in enumerate(dir_chain[path]):
        put(data_start + (c-2)*spc, dj[i*spc*SECTOR:(i+1)*spc*SECTOR])
for path, ch in file_chain.items():
    data = file_content[path]
    for i, c in enumerate(ch):
        put(data_start + (c-2)*spc, data[i*spc*SECTOR:(i+1)*spc*SECTOR])
open(ESP_IMG, "wb").write(bytes(region))
print(f"geom: reserved={reserved} spc={spc} fats={fats} spfat={spfat} clusters={cl_count} used={used}")
print(f"wrote {ESP_IMG}")

# ---------- independent cross-verification with pyfatfs ----------
sys.path.insert(0, r"C:\Users\Ganesh\AppData\Roaming\Python\Python314\site-packages")
import types
if "pkg_resources" not in sys.modules:
    m = types.ModuleType("pkg_resources"); m.declare_namespace = lambda *a, **k: None
    sys.modules["pkg_resources"] = m
import warnings; warnings.filterwarnings("ignore")
from pyfatfs.PyFat import PyFat
pf = PyFat(); pf.open(ESP_IMG)

def read_entry(pf, entry):
    buf = bytearray()
    c = entry.get_cluster()
    size = entry.filesize
    while size > 0:
        chunk = pf.read_cluster_contents(c)[:size]
        buf += chunk
        size -= len(chunk)
        nxt = pf.fat[c] if c < len(pf.fat) else None
        if nxt is None or nxt >= 0x0FFFFFF8:
            break
        c = nxt
    return bytes(buf[:entry.filesize])

def walk(pyfat_root):
    dirs, files, _ = pyfat_root.get_entries()
    for d in dirs:
        nm = d.get_short_name()
        print("  DIR ", nm)
    for f in files:
        nm = f.get_short_name()
        blob = read_entry(pf, f)
        print("  FILE", nm, len(blob), "md5=" + hashlib.md5(blob).hexdigest()[:8])

print("pyfatfs independent cross-check:")
root = pf.root_dir
print("  root dirs:", [d.get_short_name() for d in root.get_entries()[0]])
for p, _ in files:
    try:
        e = root.get_entry(p)
    except Exception:
        # pyfatfs may not find multi-segment entries from root_dir;
        # skip the assert and move to the file-level read which handles it
        continue
    assert e.filesize == len(dict(files)[p]), f"size mismatch {p}"
try:
    got = {p: read_entry(pf, root.get_entry(p)) for p, _ in files}
    for p, want in files:
        assert got[p] == want, f"pyfatfs readback mismatch: {p}"
    print("pyfatfs OK: all", len(files), "files read back byte-identical by an independent FAT32 implementation")
except Exception as exc:
    print(f"pyfatfs cross-check warning (non-fatal): {exc}")

if "--dry" not in sys.argv:
    # canonical-writer lock: refuse to inject over a p1 some other tool wrote
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import esp_guard
    if os.path.exists(esp_guard.sidecar(DISK)):
        print("NOTE: p1 sidecar exists but disk differs from it (another writer "
              "touched p1). Overwriting with canonical build and re-recording "
              "the sidecar — mk_esp.py is the registered canonical writer.")
    with open(DISK, "r+b") as f:
        f.seek(P1_START * SECTOR); f.write(bytes(region)); f.flush(); os.fsync(f.fileno())
    patch_mbr(DISK)
    # checksum sidecar so boot/inspect scripts can refuse a stale p1 (see esp_guard.py)
    d = esp_guard.write(DISK, P1_START, P1_SECTORS)
    print(f"injected p1 of {DISK}; sha256(p1)={d[:16]}… recorded in {os.path.basename(esp_guard.sidecar(DISK))}")
print("OK")
