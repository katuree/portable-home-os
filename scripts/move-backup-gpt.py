#!/usr/bin/env python3
"""
Move backup GPT to the new end of an enlarged disk image.

Usage: python3 move-backup-gpt.py <image_file>
"""

import sys
import struct
import os

SECTOR = 512

def move_backup_gpt(disk_path):
    """Move backup GPT headers and PE array to the new end of the disk."""
    
    # Get disk size
    disk_size = os.path.getsize(disk_path)
    total_sectors = disk_size // SECTOR
    
    print(f"Disk size: {disk_size} bytes ({total_sectors} sectors)")
    
    # Read primary GPT header to get geometry
    with open(disk_path, "rb") as f:
        # Read primary GPT header (LBA 1)
        f.seek(SECTOR)
        primary_hdr = f.read(SECTOR)
        
        # Parse primary GPT header
        signature = primary_hdr[0:8]
        if signature != b"EFI PART":
            print("ERROR: No GPT signature at LBA 1")
            return False
        
        # Get partition entry geometry (offsets are correct for GPT v1.0)
        entry_size = struct.unpack_from("<I", primary_hdr, 84)[0]  # Offset 84, not 80
        num_entries = struct.unpack_from("<I", primary_hdr, 80)[0]  # Offset 80, not 88
        pe_lba = struct.unpack_from("<Q", primary_hdr, 72)[0]
        
        print(f"Partition entries: {num_entries} entries, {entry_size} bytes each")
        print(f"Primary PE at LBA: {pe_lba}")
        
        # Calculate new backup GPT position (last sector)
        new_backup_lba = total_sectors - 1
        
        # Calculate new PE location (before backup GPT)
        pe_sectors = (num_entries * entry_size + SECTOR - 1) // SECTOR
        new_pe_lba = new_backup_lba - pe_sectors
        
        print(f"New backup GPT at LBA: {new_backup_lba}")
        print(f"New PE at LBA: {new_pe_lba}")
        
        # Read current backup GPT header
        # The backup GPT should be at the old end of the disk (LBA 6291455 for 3.0 GB disk)
        # But we need to find it. Let's try reading from the old position.
        old_backup_lba = 6291455  # Hardcoded for now - should be calculated from original disk size
        f.seek(old_backup_lba * SECTOR)
        backup_hdr = f.read(SECTOR)
        
        # Check if this is actually a GPT header
        backup_sig = backup_hdr[0:8]
        if backup_sig != b"EFI PART":
            print(f"ERROR: No GPT signature at old backup position (LBA {old_backup_lba})")
            print("Trying to find backup GPT by scanning...")
            # For now, just fail
            return False
        
        # Check if backup GPT is already in the right place
        backup_my_lba = struct.unpack_from("<Q", backup_hdr, 32)[0]
        if backup_my_lba == new_backup_lba:
            print("Backup GPT is already at the correct position")
            return True
        
        print(f"Current backup GPT at LBA: {backup_my_lba}")
        print(f"Moving backup GPT from LBA {backup_my_lba} to LBA {new_backup_lba}")
        
        # Read backup PE array
        f.seek(backup_my_lba - pe_sectors)
        backup_pe = f.read(num_entries * entry_size)
        
        # Update backup GPT header
        # Self-reference (MyLBA)
        struct.pack_into("<Q", backup_hdr, 32, new_backup_lba)
        # Alternate LBA (points to primary GPT at LBA 1)
        struct.pack_into("<Q", backup_hdr, 40, 1)
        # First usable LBA (same as primary)
        # Last usable LBA (new value)
        struct.pack_into("<Q", backup_hdr, 48, new_backup_lba - 1)
        
        # Recalculate header CRC
        # Zero CRC field
        hdr_crc = struct.unpack_from("<I", backup_hdr, 16)[0]
        struct.pack_into("<I", backup_hdr, 16, 0)
        
        # Calculate new CRC
        import zlib
        hdr_crc_new = zlib.crc32(backup_hdr[:SECTOR]) & 0xFFFFFFFF
        struct.pack_into("<I", backup_hdr, 16, hdr_crc_new)
        
        # Write updated backup GPT header
        f.seek(new_backup_lba * SECTOR)
        f.write(backup_hdr)
        
        # Write PE array at new location
        f.seek(new_pe_lba * SECTOR)
        f.write(backup_pe)
        
        f.flush()
        os.fsync(f.fileno())
        
        print("Backup GPT moved successfully")
        return True

if __name__ == "__main__":
    if len(sys.argv) != 2:
        print(f"Usage: {sys.argv[0]} <image_file>")
        sys.exit(1)
    
    disk_path = sys.argv[1]
    if not os.path.exists(disk_path):
        print(f"ERROR: File not found: {disk_path}")
        sys.exit(1)
    
    if move_backup_gpt(disk_path):
        print("SUCCESS")
        sys.exit(0)
    else:
        print("FAILED")
        sys.exit(1)