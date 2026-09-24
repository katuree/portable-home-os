#!/usr/bin/env python3
"""verify-gpt.py — Independent, read-only GPT integrity checker.

Parses the GPT disk image from raw bytes, recomputes CRC32s, validates
cross-references, and reports every issue found. Completely independent of
mk_esp.py and patch_mbr.py — it only reads, never writes.

Usage:
  python scripts/verify-gpt.py                    # check alpine-ram.img
  python scripts/verify-gpt.py path/to/disk.img
  python scripts/verify-gpt.py --strict            # exit 1 on any error

Exit codes:
  0 — all checks passed
  1 — one or more issues found (with --strict) or printed warnings
  2 — usage error
"""
import sys
import struct
import zlib
import os

SECTOR = 512
DEFAULT_DISK = os.path.join(
    os.path.dirname(os.path.abspath(__file__)), "..", "output", "alpine-ram.img"
)

# GPT constants
EFI_PART_SIG = b"EFI\x20PART"
EFI_SYSTEM_GUID = bytes.fromhex("C12A7328F81F11D2BA4B00A0C93EC93B")
EFI_PTYPE_GUID = bytes.fromhex("C12A7328F81F11D2BA4B00A0C93EC93B")
PROTECTIVE_MBR_TYPE = 0xEE
MINIMUM_GPT_SIZE = 34  # 1 + 32 (minimum sectors for GPT)

# GPT partition attribute bits
EFI_ATTRIBUTE_BIT = 1  # bit 0: "Legacy BIOS Bootable" — for ESP, bit 0 should be 0 (not set)
# Actually bit 0 in GPT is "read-only", bit 60 (0x1 << 60) is "Legacy BIOS Bootable"
# For ESP type, the attribute should be 0x0 or 0x1 (legacy bootable)

def crc32_gpt(data: bytes) -> int:
    """Compute CRC32 as the GPT spec defines it (same as zlib.crc32, masked to 32 bits)."""
    return zlib.crc32(data) & 0xFFFFFFFF

def read_uint32_le(data: bytes, offset: int) -> int:
    return struct.unpack("<I", data[offset:offset+4])[0]

def read_uint64_le(data: bytes, offset: int) -> int:
    return struct.unpack("<Q", data[offset:offset+8])[0]

def guid_str(data: bytes) -> str:
    """Convert 16 bytes to canonical GUID string."""
    b = data[:16]
    return f"{b[0:4].hex()}-{b[4:6].hex()}-{b[6:8].hex()}-{b[8:10].hex()}-{b[10:16].hex()}"

def decode_guid_le(data: bytes) -> str:
    """Decode a GUID stored in little-endian format to canonical string."""
    b = data[:16]
    # LE GUID: time_low(4), time_mid(2), time_high_and_version(2), ...
    return (f"{b[3]:02x}{b[2]:02x}{b[1]:02x}{b[0]:02x}-"
            f"{b[5]:02x}{b[4]:02x}-"
            f"{b[7]:02x}{b[6]:02x}-"
            f"{b[8]:02x}{b[9]:02x}-"
            f"{b[10]:02x}{b[11]:02x}{b[12]:02x}{b[13]:02x}{b[14]:02x}{b[15]:02x}")

class GPTVerifier:
    def __init__(self, disk_path: str):
        self.disk_path = disk_path
        self.file_size = os.path.getsize(disk_path)
        self.total_sectors = self.file_size // SECTOR
        self.errors = []
        self.warnings = []
        self.info = []
        
        # Parsed data
        self.protective_mbr = None
        self.primary_hdr = None
        self.primary_hdr_raw = None
        self.partition_entries_primary = []
        self.backup_hdr = None
        self.backup_hdr_raw = None
        self.partition_entries_backup = []
        
        # Validated state
        self.primary_valid = False
        self.backup_valid = False
        self.has_gpt = False
    
    def report(self, level, message):
        if level == "error":
            self.errors.append(message)
        elif level == "warn":
            self.warnings.append(message)
        else:
            self.info.append(message)
        print(f"  [{level.upper():>5}] {message}")
    
    def read_partition_entries(self, lba, count, entry_size, label=""):
        """Read partition entries from a given LBA."""
        entries = []
        with open(self.disk_path, "rb") as f:
            f.seek(lba * SECTOR)
            data = f.read(count * entry_size)
        
        for i in range(count):
            offset = i * entry_size
            if offset + entry_size > len(data):
                break
            entry_data = data[offset:offset + entry_size]
            if entry_data[0:16] == b'\x00' * 16:
                # Empty entry — end of used entries
                break
            
            entry = {
                'index': i,
                'type_guid': entry_data[0:16],
                'my_guid': entry_data[16:32],
                'starting_lba': struct.unpack('<Q', entry_data[32:40])[0],
                'attributes': struct.unpack('<Q', entry_data[40:48])[0],
                'ending_lba': struct.unpack('<Q', entry_data[48:56])[0],  # EndingLBA (offset 48, 8 bytes)
                'ending_lba_raw': struct.unpack('<Q', entry_data[48:56])[0],
                'name': entry_data[72:min(92, offset + entry_size)].decode('utf-16-le', errors='replace').rstrip('\x00'),
            }
            
            # Compute size from start/end
            entry['size_lba'] = entry['ending_lba'] - entry['starting_lba'] + 1
            entries.append(entry)
        
        return entries
    
    def check_protective_mbr(self):
        """Check the MBR at LBA 0."""
        with open(self.disk_path, "rb") as f:
            f.seek(0)
            mbr = f.read(SECTOR)
        
        self.protective_mbr = mbr
        
        # Boot signature
        if mbr[510:512] != b'\x55\xAA':
            self.report("error", f"MBR boot signature is {mbr[510:512].hex()} — should be 55AA")
            return
        self.report("info", "MBR boot signature: valid (55AA)")
        
        # Check for protective MBR entry (type 0xEE)
        prot = mbr[446:462]
        prot_type = prot[4]
        
        if prot_type == 0xEE:
            self.report("info", f"Protective MBR entry found: type=0xEE")
            prot_start = read_uint32_le(prot, 8)
            prot_size = read_uint32_le(prot, 12)
            
            if prot_size == 0:
                self.report("error", "Protective MBR entry size is 0 — GPT protection is BROKEN")
            elif prot_size < self.total_sectors:
                self.report("error", f"Protective MBR size ({prot_size}) < disk size ({self.total_sectors}) — GPT protection is INCOMPLETE")
            else:
                self.report("info", f"Protective MBR: start={prot_start} size={prot_size} — OK")
        else:
            self.report("error", f"Protective MBR type is 0x{prot_type:02X} — should be 0xEE")
        
        # Check for regular partition entries (should be none on GPT)
        for i in range(4):
            pte_off = 446 + 16 * i
            pte = mbr[pte_off:pte_off + 16]
            if pte[0] != 0:
                self.report("warn", f"MBR has regular partition entry {i} (type=0x{pte[4]:02X}) alongside GPT — this is unusual but may be legacy")
    
    def check_primary_gpt_header(self):
        """Parse and validate the primary GPT header at LBA 1."""
        with open(self.disk_path, "rb") as f:
            f.seek(SECTOR)
            raw = f.read(SECTOR)
        
        self.primary_hdr_raw = raw
        
        sig_ok = raw[0:8] == EFI_PART_SIG
        if not sig_ok:
            self.report("error", f"Primary GPT signature is {raw[0:8]} — expected 'EFI PART'")
            self.report("error", "  Primary GPT header is CORRUPTED or absent.")
            if raw[0:4] == b'EFI ':
                self.report("warn", "  First 4 bytes are 'EFI ' but full signature missing — partial corruption")
        
        # Always attempt to read what we can from the header, even if corrupted
        # (This lets the verifier report on partition entries even with a broken signature)
        if len(raw) < 92:
            self.report("error", "  Header too short (< 92 bytes)")
            return False
        
        # Revision
        revision = struct.unpack("<I", raw[8:12])[0]
        major = (revision >> 16) & 0xFFFF
        minor = revision & 0xFFFF
        if revision == 0x00010000:
            self.report("info", f"GPT revision: 1.0 (valid)")
        else:
            self.report("warn", f"GPT revision: {revision:#010x} (expected 0x00010000 for v1.0)")
        
        if sig_ok:
            self.report("info", "Primary GPT signature: valid ('EFI PART')")
        
        # Header size
        hdr_size = read_uint32_le(raw, 12)
        if hdr_size < 92:
            self.report("error", f"GPT header size {hdr_size} < minimum 92")
            return False
        self.report("info", f"GPT header size: {hdr_size} bytes")
        
        # MyLBA
        my_lba = read_uint32_le(raw, 16)
        if my_lba != 1:
            self.report("error", f"MyLBA is {my_lba} — should be 1")
        else:
            self.report("info", f"MyLBA: 1 (correct)")
        
        # AlternateLBA (backup header position)
        alt_lba = read_uint32_le(raw, 20)
        expected_alt = self.total_sectors - 1
        if alt_lba == 0:
            self.report("error", f"AlternateLBA is 0 — backup GPT header position ZEROED")
        elif alt_lba != expected_alt:
            self.report("warn", f"AlternateLBA is {alt_lba} — expected {expected_alt} (last LBA)")
        else:
            self.report("info", f"AlternateLBA: {alt_lba} (correct, last LBA)")
        
        # Reserved
        reserved = read_uint32_le(raw, 24)
        if reserved != 0:
            self.report("warn", f"GPT reserved bytes: {reserved} non-zero (expected 0)")
        
        # Parent GUID
        parent_guid = guid_str(raw[40:56])
        self.report("info", f"Disk GUID: {parent_guid}")
        
        # Partition entry array
        num_entries = read_uint32_le(raw, 76)
        entry_size = read_uint32_le(raw, 80)
        table_lba = read_uint32_le(raw, 84)
        
        self.report("info", f"Partition entries: count={num_entries}, size={entry_size}, at LBA {table_lba}")
        
        if num_entries == 0:
            self.report("error", "No partition entries in primary GPT header")
        elif num_entries > 128:
            self.report("warn", f"Unusually high partition entry count: {num_entries}")
        
        if entry_size < 128:
            self.report("error", f"Partition entry size {entry_size} < 128")
        elif entry_size > 128:
            self.report("warn", f"Partition entry size {entry_size} > 128 (non-standard)")
        
        # Read partition entries regardless of signature status
        pt_data = self.read_partition_entries(table_lba, num_entries, entry_size, "primary")
        if pt_data:
            self.partition_entries_primary = pt_data
        
        # CRC check on primary header (only meaningful if signature is OK)
        if sig_ok:
            crc_data = bytearray(raw[:hdr_size])
            crc_data[64:68] = b'\x00' * 4  # zero out CRC field
            computed_crc = crc32_gpt(bytes(crc_data))
            stored_crc = read_uint32_le(raw, 64)
            
            if stored_crc == 0:
                self.report("error", "Primary GPT header CRC is 0 — header CRC was ZEROED (corruption)")
            elif stored_crc == computed_crc:
                self.report("info", f"Primary GPT header CRC: valid ({stored_crc:#010x})")
                self.primary_valid = True
            else:
                self.report("error", f"Primary GPT header CRC mismatch: stored={stored_crc:#010x} computed={computed_crc:#010x} — header CORRUPTED")
        
        # CRC check on primary partition entry array (only meaningful if signature is OK)
        if sig_ok and pt_data:
            pt_size = num_entries * entry_size
            with open(self.disk_path, "rb") as f:
                f.seek(table_lba * SECTOR)
                pt_raw = f.read(pt_size)
            pt_crc_data = bytearray(pt_raw)
            pt_computed = crc32_gpt(bytes(pt_crc_data))
            pt_stored = read_uint32_le(raw, 68)
            if pt_stored == 0:
                self.report("error", "Primary partition entry array CRC is 0 — was ZEROED (corruption)")
            elif pt_stored == pt_computed:
                self.report("info", f"Primary partition entry array CRC: valid ({pt_stored:#010x})")
            else:
                self.report("error", f"Primary partition entry array CRC mismatch: stored={pt_stored:#010x} computed={pt_computed:#010x} — array CORRUPTED")
        
        return self.primary_valid
    
    def check_backup_gpt_header(self):
        """Parse and validate the backup GPT header."""
        if not self.primary_hdr_raw:
            self.report("error", "Cannot check backup: primary header not parsed")
            return False
        
        alt_lba = read_uint32_le(self.primary_hdr_raw, 20)
        
        if alt_lba == 0:
            self.report("error", "Backup GPT header: position is 0 — NOT PRESENT")
            return False
        
        if alt_lba >= self.total_sectors:
            self.report("error", f"Backup GPT header position {alt_lba} >= disk size {self.total_sectors}")
            return False
        
        with open(self.disk_path, "rb") as f:
            f.seek(alt_lba * SECTOR)
            raw = f.read(SECTOR)
        
        self.backup_hdr_raw = raw
        
        if raw[0:8] != EFI_PART_SIG:
            self.report("error", f"Backup GPT signature is {raw[0:8]} — expected 'EFI PART'")
            return False
        
        self.report("info", "Backup GPT signature: valid ('EFI PART')")
        
        # MyLBA of backup should point to itself
        bk_my_lba = read_uint32_le(raw, 16)
        if bk_my_lba != alt_lba:
            self.report("warn", f"Backup MyLBA is {bk_my_lba} — should be {alt_lba}")
        else:
            self.report("info", f"Backup MyLBA: {alt_lba} (self-referencing, correct)")
        
        # AlternateLBA of backup should be 1
        bk_alt = read_uint32_le(raw, 20)
        if bk_alt != 1:
            self.report("warn", f"Backup AlternateLBA is {bk_alt} — should be 1")
        
        # CRC check
        hdr_size = read_uint32_le(raw, 12)
        crc_data = bytearray(raw[:hdr_size])
        crc_data[64:68] = b'\x00' * 4
        computed_crc = crc32_gpt(bytes(crc_data))
        stored_crc = read_uint32_le(raw, 64)
        
        if stored_crc == 0:
            self.report("error", "Backup GPT header CRC is 0 — was ZEROED (corruption)")
        elif stored_crc == computed_crc:
            self.report("info", f"Backup GPT header CRC: valid ({stored_crc:#010x})")
            self.backup_valid = True
        else:
            self.report("error", f"Backup GPT header CRC mismatch: stored={stored_crc:#010x} computed={computed_crc:#010x}")
        
        # Partition entry array CRC
        bk_num_ents = read_uint32_le(raw, 76)
        bk_ent_size = read_uint32_le(raw, 80)
        bk_pt_lba = read_uint32_le(raw, 84)
        
        if bk_num_ents > 0:
            pt_data = self.read_partition_entries(bk_pt_lba, bk_num_ents, bk_ent_size, "backup")
            if pt_data:
                self.partition_entries_backup = pt_data
                pt_size = bk_num_ents * bk_ent_size
                with open(self.disk_path, "rb") as f:
                    f.seek(bk_pt_lba * SECTOR)
                    pt_raw = f.read(pt_size)
                pt_crc_data = bytearray(pt_raw)
                pt_computed = crc32_gpt(bytes(pt_crc_data))
                pt_stored = read_uint32_le(raw, 68)
                if pt_stored == 0:
                    self.report("error", "Backup partition entry array CRC is 0 — was ZEROED")
                elif pt_stored == pt_computed:
                    self.report("info", f"Backup partition entry array CRC: valid ({pt_stored:#010x})")
                else:
                    self.report("error", f"Backup partition entry array CRC mismatch: stored={pt_stored:#010x} computed={pt_computed:#010x}")
        
        return self.backup_valid
    
    def check_cross_references(self):
        """Validate cross-references between primary and backup GPT headers."""
        if not self.primary_hdr_raw:
            return
        
        my_lba = read_uint32_le(self.primary_hdr_raw, 16)
        alt_lba = read_uint32_le(self.primary_hdr_raw, 20)
        
        expected_alt = self.total_sectors - 1
        
        if alt_lba != expected_alt:
            self.report("error", f"Cross-ref: AlternateLBA ({alt_lba}) != total_sectors-1 ({expected_alt})")
        else:
            self.report("info", f"Cross-ref: AlternateLBA ({alt_lba}) == total_sectors-1 ({expected_alt}) ✓")
        
        if self.backup_hdr_raw:
            bk_my_lba = read_uint32_le(self.backup_hdr_raw, 16)
            bk_alt = read_uint32_le(self.backup_hdr_raw, 20)
            
            if bk_my_lba != alt_lba:
                self.report("error", f"Cross-ref: Backup MyLBA ({bk_my_lba}) != primary AlternateLBA ({alt_lba})")
            else:
                self.report("info", f"Cross-ref: Backup MyLBA ({bk_my_lba}) == primary AlternateLBA ({alt_lba}) ✓")
            
            if bk_alt != my_lba:
                self.report("error", f"Cross-ref: Backup AlternateLBA ({bk_alt}) != primary MyLBA ({my_lba})")
            else:
                self.report("info", f"Cross-ref: Backup AlternateLBA ({bk_alt}) == primary MyLBA ({my_lba}) ✓")
        
        # Check partition entry count consistency
        if (self.partition_entries_primary and self.partition_entries_backup and
            len(self.partition_entries_primary) > 0 and len(self.partition_entries_backup) > 0):
            # Compare entries
            min_count = min(len(self.partition_entries_primary), len(self.partition_entries_backup))
            mismatches = 0
            for i in range(min_count):
                p1 = self.partition_entries_primary[i]
                p2 = self.partition_entries_backup[i]
                if (p1['starting_lba'] != p2['starting_lba'] or
                    p1['ending_lba'] != p2['ending_lba'] or
                    p1['type_guid'] != p2['type_guid'] or
                    p1['my_guid'] != p2['my_guid']):
                    mismatches += 1
                    self.report("warn", f"Entry {i} differs between primary and backup:")
                    self.report("warn", f"  Primary:  type={guid_str(p1['type_guid'])} start={p1['starting_lba']} end={p1['ending_lba']}")
                    self.report("warn", f"  Backup:   type={guid_str(p2['type_guid'])} start={p2['starting_lba']} end={p2['ending_lba']}")
            
            if mismatches == 0:
                self.report("info", f"All {min_count} partition entries match between primary and backup ✓")
            else:
                self.report("error", f"{mismatches} partition entry mismatch(es) between primary and backup")
    
    def check_partition_entries(self):
        """Validate individual partition entries."""
        if not self.partition_entries_primary:
            return
        
        print("\n  Partition table:")
        print(f"    {'#':>2}  {'Type GUID':>38}  {'Start':>8}  {'End':>8}  {'Size(LBA)':>10}  {'Attrs':>18}  {'Name'}")
        print(f"    {'-'*2}  {'-'*38}  {'-'*7}  {'-'*7}  {'-'*9}  {'-'*16}  {'-'*15}")
        
        esp_found = False
        linux_found = False
        esp_entry = None
        
        for entry in self.partition_entries_primary:
            type_hex = entry['type_guid'].hex()
            my_guid_hex = entry['my_guid'].hex()
            start = entry['starting_lba']
            end = entry['ending_lba']
            size = entry['size_lba']
            attrs = entry['attributes']
            name = entry['name']
            
            type_canonical = decode_guid_le(entry['type_guid'])
            my_canonical = decode_guid_le(entry['my_guid'])
            
            type_label = ""
            if entry['type_guid'] == EFI_SYSTEM_GUID:
                type_label = "EFI System"
                esp_found = True
                esp_entry = entry
            elif type_hex == "0fc63daf848347728e793d69d8477de4":
                type_label = "Linux FS"
                linux_found = True
            
            print(f"    {entry['index']+1:>2}  {type_canonical:>38}  {start:>8}  {end:>8}  {size:>10}  {attrs:>18}  {name}")
            
            # Validate entry
            if start > end:
                self.report("error", f"  Entry {entry['index']+1}: start ({start}) > end ({end}) — INVALID")
            
            if start == 0 and entry['index'] > 0:
                self.report("error", f"  Entry {entry['index']+1}: starting LBA is 0 (should only be entry 1)")
            
            if entry['index'] > 0 and start < 2048:
                self.report("warn", f"  Entry {entry['index']+1}: starting LBA {start} < 2048 (reserved region overlap)")
            
            # ESP attribute check
            if entry['type_guid'] == EFI_SYSTEM_GUID:
                esp_attr = attrs & (1 << 60)
                if esp_attr:
                    self.report("info", f"  Entry {entry['index']+1} (ESP): has Legacy BIOS Bootable attribute")
                else:
                    self.report("warn", f"  Entry {entry['index']+1} (ESP): no Legacy BIOS Bootable attribute (attrs={attrs:#018x})")
        
        if not esp_found:
            self.report("error", "No EFI System partition (type C12A7328...) found in primary GPT")
        elif esp_entry:
            # Validate ESP entry fields
            expected_start = 2048  # should be at LBA 2048
            if esp_entry['starting_lba'] != expected_start:
                self.report("error", f"  ESP starting LBA is {esp_entry['starting_lba']} — should be {expected_start}")
            
            # Check for swapped start/size by looking at the entry raw data
            # We can't directly check this from parsed data, but we can flag if size is suspiciously small
            if esp_entry['size_lba'] == 1:
                self.report("error", "  ESP size is 1 LBA (512 bytes) — this is clearly wrong, likely start/size field swap")
            elif esp_entry['size_lba'] < 2048:
                self.report("warn", f"  ESP size is {esp_entry['size_lba']} LBA — unusually small")
    
    def check_firmware_bootability(self):
        """Check if firmware could actually boot from this disk."""
        esp_candidates = [e for e in self.partition_entries_primary if e['type_guid'] == EFI_SYSTEM_GUID]
        if not esp_candidates:
            self.report("error", "Firmware bootability: NO EFI System partition found — cannot boot UEFI")
            return
        esp_entry = esp_candidates[0]
        
        # Check ESP is in the first 4GB (firmware requirement)
        if esp_entry['starting_lba'] * SECTOR > 0x100000000:
            self.report("error", f"Firmware bootability: ESP starts at LBA {esp_entry['starting_lba']} ({esp_entry['starting_lba']*SECTOR//1024//1024}MB) — beyond 4GB firmware limit")
        else:
            self.report("info", f"Firmware bootability: ESP within 4GB limit (LBA {esp_entry['starting_lba']})")
        
        # Check ESP has correct size
        if esp_entry['size_lba'] < 2048:
            self.report("error", f"Firmware bootability: ESP is only {esp_entry['size_lba']} LBA (512 bytes) — too small for EFI binaries")
        else:
            self.report("info", f"Firmware bootability: ESP size OK ({esp_entry['size_lba']} LBA = {esp_entry['size_lba']*512//1024}KB)")
        
        # Check Linux FS partition exists
        linux_entry = next((e for e in self.partition_entries_primary 
                          if e['type_guid'].hex() == "0fc63daf848347728e793d69d8477de4"), None)
        if linux_entry:
            self.report("info", f"Linux FS partition found at LBA {linux_entry['starting_lba']} ({linux_entry['size_lba']} LBA)")
        else:
            self.report("warn", "No Linux filesystem partition found in GPT")
    
    def check_ext4_magic(self):
        """Verify ext4 superblock magic on Linux FS partition."""
        linux_entry = next((e for e in self.partition_entries_primary 
                          if e['type_guid'].hex() == "0fc63daf848347728e793d69d8477de4"), None)
        if not linux_entry:
            self.report("warn", "Cannot check ext4: no Linux FS partition found")
            return
        
        part_start = linux_entry['starting_lba'] * SECTOR
        superblock_offset = part_start + 1024
        magic_offset = superblock_offset + 56  # ext2/ext3/ext4 magic at offset 56 within superblock
        
        with open(self.disk_path, "rb") as f:
            f.seek(magic_offset)
            magic = f.read(2)
        
        if len(magic) == 2:
            magic_val = struct.unpack("<H", magic)[0]
            if magic_val == 0xEF53:
                self.report("info", f"ext4 magic at offset {magic_offset}: 0xEF53 (valid) ✓")
            elif magic_val == 0x53EF:
                self.report("warn", f"ext4 magic at offset {magic_offset}: 0x53EF (byte-swapped — endianness issue?)")
            else:
                self.report("error", f"ext4 magic at offset {magic_offset}: 0x{magic_val:04X} (expected 0xEF53)")
        else:
            self.report("error", f"Cannot read magic at offset {magic_offset} (past EOF or I/O error)")
    
    def run(self):
        """Run all checks."""
        print(f"=== GPT Integrity Verifier ===")
        print(f"Disk: {self.disk_path}")
        print(f"Size: {self.file_size} bytes ({self.total_sectors} sectors)")
        print()
        
        # Phase 1: MBR check
        print("--- MBR Check ---")
        self.check_protective_mbr()
        
        # Phase 2: Primary GPT header
        print("\n--- Primary GPT Header ---")
        self.primary_valid = self.check_primary_gpt_header()
        
        # Phase 3: Backup GPT header
        print("\n--- Backup GPT Header ---")
        if self.primary_hdr_raw:
            hdr_alt_lba = read_uint32_le(self.primary_hdr_raw, 20)
            if hdr_alt_lba > 0 and hdr_alt_lba < self.total_sectors:
                self.backup_valid = self.check_backup_gpt_header()
            else:
                self.report("error", f"Skipped: AlternateLBA from header is {hdr_alt_lba} (invalid)")
        else:
            self.report("error", "Skipped: primary header not available")
        
        # Phase 4: Cross-references (try even with corrupted header if we have data)
        print("\n--- Cross-References ---")
        self.check_cross_references()
        
        # Phase 5: Partition entries
        print("\n--- Partition Entries ---")
        self.check_partition_entries()
        
        # Phase 6: Firmware bootability (try even with corrupted header)
        print("\n--- Firmware Bootability ---")
        if self.partition_entries_primary:
            self.check_firmware_bootability()
        else:
            self.report("error", "No partition entries to analyze")
        
        # Phase 7: Filesystem sanity
        print("\n--- Filesystem Sanity ---")
        if self.partition_entries_primary:
            self.check_ext4_magic()
        else:
            self.report("warn", "No partition entries for filesystem check")
        
        # Summary
        print("\n" + "=" * 60)
        total_errors = len(self.errors)
        total_warns = len(self.warnings)
        
        if total_errors == 0 and total_warns == 0:
            print("RESULT: ALL CHECKS PASSED ✓")
        else:
            print(f"RESULT: {total_errors} error(s), {total_warns} warning(s) found")
            if total_errors > 0:
                print("\nErrors:")
                for e in self.errors:
                    print(f"  ✗ {e}")
            if total_warns > 0:
                print("\nWarnings:")
                for w in self.warnings:
                    print(f"  ⚠ {w}")
        
        return total_errors


if __name__ == "__main__":
    strict = "--strict" in sys.argv
    disk = sys.argv[1] if len(sys.argv) > 1 else DEFAULT_DISK
    
    if not os.path.exists(disk):
        print(f"Error: {disk} not found", file=sys.stderr)
        sys.exit(2)
    
    verifier = GPTVerifier(disk)
    errors = verifier.run()
    
    if strict and errors > 0:
        sys.exit(1)
    elif errors > 0:
        sys.exit(1)
    sys.exit(0)
