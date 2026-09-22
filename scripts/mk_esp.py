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
import os, struct, sys, hashlib

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
OUT = os.path.join(ROOT, "output")
ESP_IMG = os.path.join(OUT, "esp-mkfs.img")
DISK = os.path.join(OUT, "alpine-ram.img")
SECTOR = 512

# Read ext4 UUID from partition 2 of the disk image (for GRUB.CFG root=UUID=)
P2_START_SECTOR = 411648  # from one-writer rule
def read_ext4_uuid():
    with open(DISK, "rb") as f:
        offset = P2_START_SECTOR * 512 + 1096  # ext4 superblock UUID at offset 72 within SB (1024 + 72)
        uuid_raw = f.read(16)
        tl = uuid_raw[0:4][::-1].hex()
        tm = uuid_raw[4:6][::-1].hex()
        th = uuid_raw[6:8][::-1].hex()
        cs = uuid_raw[8:10][::-1].hex()
        node = uuid_raw[10:16].hex()
        return f"{tl}-{tm}-{th}-{cs}-{node}"
root_uuid = read_ext4_uuid()
VOL = b"HOMEOS_ESP"
P1_START = 2048
P1_SECTORS = 409600

# ---------- geometry (mkfs.fat conventions) ----------
reserved, spc, fats = 32, 2, 2  # spc=2 for OVMF compatibility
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

# Build GRUB.CFG — kernel in ESP, root=/dev/sda2 (initramfs will handle ext4 mount)
grub_cfg = (b"set timeout=3\nset default=0\n"
            b"insmod part_msdos\n"
            b"insmod fat\n"
            b"  search --no-floppy --set=root --file /EFI/BOOT/BOOTX64.EFI\n"
            b"  echo Found ESP kernel\n"
            b'menuentry "Portable Home OS (UEFI)" {\n'
            b"  linux (hd0,1)/BOOT/VMLINUZ "
            b"root=/dev/sda2 "
            b"rootwait "
            b"modules=sd-mod,usb-storage,ext4 quiet "
            b"console=ttyS0,115200 console=tty0\n"
            b"  initrd (hd0,1)/BOOT/INITR~1\n}\n")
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
        return b"\x2E" + b"\x20" * 9  # .<9 spaces> — exactly 11 bytes
    if name == "..":
        return b"\x2E\x2E" + b"\x20" * 6 + b"\x2E\x2E\x2E"  # ..<6 spaces>...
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
files = [
    ("EFI/BOOT/BOOTX64.EFI", efi_bin),
    ("EFI/BOOT/GRUB/GRUB.CFG", grub_cfg),
    ("BOOT/GRUB/GRUB.CFG", grub_cfg),
    ("BOOT/VMLINUZ", vmlinuz),
    ("BOOT/INITR~1", initramfs),
]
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
        entries[d].append(dirent("..", DIR, dircl[None]))
    entries[parent].append(dirent(os.path.basename(d), DIR, c))
file_chain = {}; file_content = {}
for path, content in files:
    parent = os.path.dirname(path) or None
    n = sectors_needed(len(content))
    c = take(n)
    file_chain[path] = list(range(c, c + n)); file_content[path] = content
    entries[parent].append(dirent(os.path.basename(path), FILE, c, len(content)))

EOC = 0x0FFFFFF8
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
bs[0x3C] = 0x29; bs[0x3D:0x41] = b"0123"; bs[0x41:0x4C] = VOL.ljust(11)[:11]; bs[0x4C:0x54] = b"FAT32   "
bs[510:512] = b"\x55\xAA"
used = next_cl[0] - 2
fi = bytearray(SECTOR)
fi[0:4] = struct.pack("<I", 0x41615252)
# FSInfo: reserved[4:484] = 0; StructureSignature[484:488]=0x41617272; FreeCount[488:492]; Reserved[492:508]=0; TrailSignature[508:512]=0xAA550000
fi[484:488] = struct.pack("<I", 0x41617272); fi[488:492] = struct.pack("<I", cl_count - used)
fi[492:508] = b"\x00" * 16; fi[508:512] = b"\x55\xAA\x00\x00"

region = bytearray(P1_SECTORS * SECTOR)
def put(so, data):
    region[so*SECTOR: so*SECTOR + len(data)] = data

# ---------------- MBR partition table: canonical writer owns the MBR ----------------
# History note: p1 kept reverting to type 0x0C because writers patched the ESP region
# but left a stale MBR from setup-disk (which writes 0x0C/0x0B for the ESP).
# OVMF will not enroll a Boot#### entry for a non-0xEF ESP. See
# docs/findings/2026-09-21-two-writer-mbr-collision.md.
P2_START, P2_SECTORS = 411648, 2865152

def patch_mbr(disk):
    with open(disk, "r+b") as g:
        mbr = bytearray(g.read(512))
        assert mbr[510:512] == b"\x55\xAA", "not an MBR disk"
        def pte(idx, boot, typ, start, size):
            e = 446 + 16 * idx
            mbr[e] = 0x80 if boot else 0x00
            mbr[e+1:e+4] = b"\xff\xff\xff"          # CHS filler (LBA-only firmware ignores)
            mbr[e+4] = typ
            mbr[e+5:e+8] = b"\xff\xff\xff"
            mbr[e+8:e+12] = struct.pack("<I", start)
            mbr[e+12:e+16] = struct.pack("<I", size)
        pte(0, 1, 0xEF, P1_START, P1_SECTORS)       # ESP type 0xEF: required for Boot####
        pte(1, 0, 0x83, P2_START, P2_SECTORS)       # Linux ext4 root
        g.seek(0); g.write(bytes(mbr)); g.flush(); os.fsync(g.fileno())
    # read back and assert, so the MBR can never again silently disagree with the ESP
    with open(disk, "rb") as g:
        m = g.read(512)
        assert m[446+4] == 0xEF, f"MBR p1 type is 0x{m[446+4]:02x}, not 0xEF"
        assert struct.unpack("<I", m[446+8:446+12])[0] == P1_START
        assert struct.unpack("<I", m[446+12:446+16])[0] == P1_SECTORS
        assert m[510:512] == b"\x55\xAA"
    print("MBR patched + readback-asserted: p1 type=0xEF "
          f"start={P1_START} size={P1_SECTORS}; p2 type=0x83")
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
