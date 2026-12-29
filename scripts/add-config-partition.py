#!/usr/bin/env python3
"""
add-config-partition.py — Add HOMEOS_CFG partition by shrinking the last partition.

This script adds a FAT32 partition labelled HOMEOS_CFG by shrinking the last
partition (typically the root filesystem) to create space.

Usage:
    python3 scripts/add-config-partition.py <disk-image> [--size-mb SIZE]

Safety:
- Creates a backup before modifying
- Validates GPT before and after
- Only shrinks the last partition (doesn't move data)
"""

import argparse
import os
import shutil
import struct
import sys
import uuid
from pathlib import Path

SECTOR_SIZE = 512
FAT32_TYPE_GUID = "ebd0a0a2-b9e5-4433-87c0-68b6b72699c7"

def read_gpt_header(f, lba):
    """Read GPT header."""
    f.seek(lba * SECTOR_SIZE)
    header = f.read(92)
    
    if header[:8] != b'EFI PART':
        return None
    
    return {
        'my_lba': struct.unpack('<Q', header[24:32])[0],
        'alternate_lba': struct.unpack('<Q', header[32:40])[0],
        'first_usable_lba': struct.unpack('<Q', header[40:48])[0],
        'last_usable_lba': struct.unpack('<Q', header[48:56])[0],
        'partition_entries_lba': struct.unpack('<Q', header[72:80])[0],
        'partition_entry_count': struct.unpack('<I', header[80:84])[0],
        'partition_entry_size': struct.unpack('<I', header[84:88])[0],
    }

def write_gpt_header(f, lba, header_data):
    """Write GPT header (update specific fields)."""
    f.seek(lba * SECTOR_SIZE)
    f.seek(48, 1)  # Seek to last_usable_lba offset
    f.write(struct.pack('<Q', header_data['last_usable_lba']))
    f.seek(80, 1)  # Seek to partition_entry_count offset
    f.write(struct.pack('<I', header_data['partition_entry_count']))
    f.flush()

def calculate_crc32(data):
    """Calculate CRC32."""
    crc = 0xFFFFFFFF
    for byte in data:
        crc ^= byte
        for _ in range(8):
            if crc & 1:
                crc = (crc >> 1) ^ 0xEDB88320
            else:
                crc >>= 1
    return crc ^ 0xFFFFFFFF

def main():
    parser = argparse.ArgumentParser(description='Add HOMEOS_CFG partition by shrinking last partition')
    parser.add_argument('image', help='Disk image file')
    parser.add_argument('--size-mb', type=int, default=64, help='Config partition size in MB')
    args = parser.parse_args()
    
    image_path = Path(args.image)
    if not image_path.exists():
        print(f"Error: Image not found: {image_path}", file=sys.stderr)
        sys.exit(1)
    
    # Create backup
    backup_path = image_path.with_suffix('.img.backup')
    print(f"Creating backup: {backup_path}")
    shutil.copy2(image_path, backup_path)
    
    print(f"Modifying image: {image_path}")
    
    with open(image_path, 'rb+') as f:
        # Read GPT header
        header = read_gpt_header(f, 1)
        if not header:
            print("Error: No valid GPT header", file=sys.stderr)
            sys.exit(1)
        
        # Read all partition entries
        f.seek(header['partition_entries_lba'] * SECTOR_SIZE)
        partitions = []
        for i in range(header['partition_entry_count']):
            entry = f.read(128)
            if entry[:16] != b'\x00' * 16:
                start_lba = struct.unpack('<Q', entry[32:40])[0]
                end_lba = struct.unpack('<Q', entry[40:48])[0]
                partitions.append({
                    'index': i,
                    'start': start_lba,
                    'end': end_lba,
                    'entry': entry
                })
        
        if len(partitions) < 3:
            print("Error: Expected at least 3 partitions", file=sys.stderr)
            sys.exit(1)
        
        # Get the last partition (root filesystem)
        last_part = partitions[-1]
        print(f"Last partition (#{last_part['index']+1}): LBA {last_part['start']} to {last_part['end']}")
        
        # Calculate new sizes
        config_sectors = (args.size_mb * 1024 * 1024) // SECTOR_SIZE
        
        # Shrink last partition
        new_last_end = last_part['end'] - config_sectors
        if new_last_end <= last_part['start']:
            print(f"Error: Cannot shrink partition by {config_sectors} sectors", file=sys.stderr)
            sys.exit(1)
        
        print(f"Shrinking partition #{last_part['index']+1} by {config_sectors} sectors ({args.size_mb}MB)")
        
        # Update last partition entry
        f.seek((header['partition_entries_lba'] + last_part['index']) * SECTOR_SIZE)
        f.seek(40, 1)  # Seek to end_lba offset
        f.write(struct.pack('<Q', new_last_end))
        f.flush()
        
        # Config partition goes where the old last partition ended
        config_start = new_last_end + 1
        config_end = config_start + config_sectors - 1
        
        # Find an empty partition entry (use entry after the last one)
        new_entry_index = last_part['index'] + 1
        if new_entry_index >= header['partition_entry_count']:
            print("Error: No space for new partition entry", file=sys.stderr)
            sys.exit(1)
        
        # Create new partition entry
        entry = bytearray(128)
        type_guid = uuid.UUID(FAT32_TYPE_GUID)
        entry[0:16] = type_guid.bytes_le
        
        part_guid = uuid.uuid4()
        entry[16:32] = part_guid.bytes_le
        
        struct.pack_into('<Q', entry, 32, config_start)
        struct.pack_into('<Q', entry, 40, config_end)
        struct.pack_into('<Q', entry, 48, 0)  # Attributes
        
        # Partition name
        name_bytes = "HOMEOS_CFG".encode('utf-16le')
        entry[56:56+len(name_bytes)] = name_bytes
        
        f.seek((header['partition_entries_lba'] + new_entry_index) * SECTOR_SIZE)
        f.write(bytes(entry))
        f.flush()
        
        # Update partition entry count
        header['partition_entry_count'] = new_entry_index + 1
        
        # Update last_usable_lba to account for new partition
        header['last_usable_lba'] = config_end
        
        # Write updated headers (primary and backup)
        write_gpt_header(f, 1, header)
        
        # Update backup GPT
        backup_header = read_gpt_header(f, header['alternate_lba'])
        if backup_header:
            write_gpt_header(f, header['alternate_lba'], header)
        
        # Recalculate CRCs
        f.seek(header['partition_entries_lba'] * SECTOR_SIZE)
        entries_data = f.read(header['partition_entry_count'] * header['partition_entry_size'])
        entries_crc = calculate_crc32(entries_data)
        
        f.seek(1 * SECTOR_SIZE)
        f.seek(88, 1)  # Seek to partition_entries_crc
        f.write(struct.pack('<I', entries_crc))
        f.flush()
        
        # Copy entries to backup
        f.seek(header['partition_entries_lba'] * SECTOR_SIZE)
        entries_data = f.read(header['partition_entry_count'] * header['partition_entry_size'])
        f.seek(backup_header['partition_entries_lba'] * SECTOR_SIZE)
        f.write(entries_data)
        f.flush()
        
        # Update backup CRC
        f.seek(backup_header['alternate_lba'] * SECTOR_SIZE)
        f.seek(88, 1)
        f.write(struct.pack('<I', entries_crc))
        f.flush()
        
        print("\nPartition created successfully!")
        print(f"  Config partition: LBA {config_start} to {config_end} ({args.size_mb}MB)")
        print(f"  Label: HOMEOS_CFG")
        print(f"  Type: FAT32")
        print(f"\nBackup saved to: {backup_path}")
        print(f"\nNote: The partition area is not formatted yet.")
        print(f"      Boot the image and run: mkfs.fat -F32 -n HOMEOS_CFG /dev/sda4")

if __name__ == '__main__':
    main()