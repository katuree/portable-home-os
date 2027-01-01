#!/usr/bin/env python3
"""fix-gpt-crc.py — Fix GPT partition entry array CRC mismatches.

This script recomputes the CRC32 for the partition entry arrays (primary and
backup) and writes the correct values into the GPT headers. It does NOT modify
the partition entries themselves — only the CRC fields in the headers.

Usage:
  python scripts/fix-gpt-crc.py <disk-image>
"""
import sys
import struct
import zlib
import os

SECTOR = 512
EFI_PART_SIG = b"EFI PART"

def crc32_gpt(data: bytes) -> int:
    """Compute CRC32 as the GPT spec defines it (same as zlib.crc32, masked to 32 bits)."""
    return zlib.crc32(data) & 0xFFFFFFFF

def fix_gpt_crc(disk_path: str):
    disk_size = os.path.getsize(disk_path)
    total_sectors = disk_size // SECTOR
    
    with open(disk_path, "r+b") as f:
        # Read primary GPT header (LBA 1)
        f.seek(1 * SECTOR)
        primary_hdr = f.read(512)
        
        if primary_hdr[:8] != EFI_PART_SIG:
            print(f"ERROR: No GPT signature at LBA 1")
            return False
        
        # Parse primary header fields
        hdr_size = struct.unpack("<I", primary_hdr[12:16])[0]
        partition_entry_lba = struct.unpack("<Q", primary_hdr[72:80])[0]
        num_entries = struct.unpack("<I", primary_hdr[80:84])[0]
        entry_size = struct.unpack("<I", primary_hdr[84:88])[0]
        stored_pe_crc = struct.unpack("<I", primary_hdr[88:92])[0]
        
        print(f"Primary GPT header:")
        print(f"  Header size: {hdr_size}")
        print(f"  Partition entry LBA: {partition_entry_lba}")
        print(f"  Num entries: {num_entries}")
        print(f"  Entry size: {entry_size}")
        print(f"  Stored PE CRC: 0x{stored_pe_crc:08x}")
        
        # Read partition entry array
        f.seek(partition_entry_lba * SECTOR)
        pe_data = f.read(num_entries * entry_size)
        
        # Compute correct CRC (hash the array unchanged per GPT spec)
        computed_pe_crc = crc32_gpt(pe_data)
        print(f"  Computed PE CRC: 0x{computed_pe_crc:08x}")
        
        if stored_pe_crc != computed_pe_crc:
            print(f"  FIXING: Primary PE CRC mismatch")
            # Write corrected CRC into primary header (offset 88)
            f.seek(1 * SECTOR + 88)
            f.write(struct.pack("<I", computed_pe_crc))
            
            # Recompute and write primary header CRC (offset 16)
            f.seek(1 * SECTOR)
            hdr = bytearray(f.read(92))
            hdr[16:20] = b'\x00\x00\x00\x00'  # Zero CRC field
            hdr_crc = crc32_gpt(bytes(hdr))
            f.seek(1 * SECTOR + 16)
            f.write(struct.pack("<I", hdr_crc))
            print(f"  Fixed primary header CRC: 0x{hdr_crc:08x}")
        else:
            print(f"  Primary PE CRC: OK")
        
        # Read backup GPT header (last LBA)
        backup_lba = total_sectors - 1
        f.seek(backup_lba * SECTOR)
        backup_hdr = f.read(512)
        
        if backup_hdr[:8] != EFI_PART_SIG:
            print(f"WARNING: No backup GPT signature at LBA {backup_lba}")
            return True
        
        # Parse backup header
        backup_pe_lba = struct.unpack("<Q", backup_hdr[72:80])[0]
        backup_num_entries = struct.unpack("<I", backup_hdr[80:84])[0]
        backup_entry_size = struct.unpack("<I", backup_hdr[84:88])[0]
        backup_stored_pe_crc = struct.unpack("<I", backup_hdr[88:92])[0]
        
        print(f"\nBackup GPT header (LBA {backup_lba}):")
        print(f"  Partition entry LBA: {backup_pe_lba}")
        print(f"  Num entries: {backup_num_entries}")
        print(f"  Entry size: {backup_entry_size}")
        print(f"  Stored PE CRC: 0x{backup_stored_pe_crc:08x}")
        
        # Read backup partition entry array
        f.seek(backup_pe_lba * SECTOR)
        backup_pe_data = f.read(backup_num_entries * backup_entry_size)
        
        # Compute correct CRC
        backup_computed_pe_crc = crc32_gpt(backup_pe_data)
        print(f"  Computed PE CRC: 0x{backup_computed_pe_crc:08x}")
        
        if backup_stored_pe_crc != backup_computed_pe_crc:
            print(f"  FIXING: Backup PE CRC mismatch")
            # Write corrected CRC into backup header (offset 88)
            f.seek(backup_lba * SECTOR + 88)
            f.write(struct.pack("<I", backup_computed_pe_crc))
            
            # Recompute and write backup header CRC (offset 16)
            f.seek(backup_lba * SECTOR)
            hdr = bytearray(f.read(92))
            hdr[16:20] = b'\x00\x00\x00\x00'  # Zero CRC field
            hdr_crc = crc32_gpt(bytes(hdr))
            f.seek(backup_lba * SECTOR + 16)
            f.write(struct.pack("<I", hdr_crc))
            print(f"  Fixed backup header CRC: 0x{hdr_crc:08x}")
        else:
            print(f"  Backup PE CRC: OK")
        
        f.flush()
        os.fsync(f.fileno())
    
    print(f"\nGPT CRC fix complete.")
    return True

if __name__ == "__main__":
    if len(sys.argv) != 2:
        print(f"Usage: {sys.argv[0]} <disk-image>")
        sys.exit(2)
    
    disk_path = sys.argv[1]
    if not os.path.exists(disk_path):
        print(f"ERROR: File not found: {disk_path}")
        sys.exit(2)
    
    # Safety check: refuse to write to a physical disk
    if disk_path.startswith("/dev/"):
        print(f"ERROR: Refusing to write to a physical device: {disk_path}")
        sys.exit(2)
    
    success = fix_gpt_crc(disk_path)
    sys.exit(0 if success else 1)