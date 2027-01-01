#!/usr/bin/env python3
"""write-protective-mbr.py — Write a single protective MBR entry (type 0xEE).

This script writes a protective MBR with a single entry covering the whole disk.
It preserves any existing boot code in bytes 0..445 (currently zero).

Usage:
  python scripts/write-protective-mbr.py <disk-image>
"""
import sys
import struct
import os

SECTOR = 512

def write_protective_mbr(disk_path: str):
    disk_size = os.path.getsize(disk_path)
    disk_sectors = disk_size // SECTOR
    
    print(f"Disk: {disk_path}")
    print(f"Size: {disk_size} bytes ({disk_sectors} sectors)")
    
    with open(disk_path, "r+b") as f:
        f.seek(0)
        mbr = bytearray(f.read(SECTOR))
        
        # Preserve boot code area (bytes 0..445) — currently zero
        # Zero all 4 partition table entries
        mbr[446:510] = b"\x00" * 64
        
        # Write single protective entry at index 0 (base 446)
        # Layout: boot@0, CHS-start@1-3, type@4, CHS-end@5-7, LBA-start@8-11, size@12-15
        mbr[446 + 0] = 0x00           # boot flag
        mbr[446 + 1:446 + 4] = b"\x00\x02\x00"  # CHS start (harmless)
        mbr[446 + 4] = 0xEE           # type = protective MBR
        mbr[446 + 5:446 + 8] = b"\xf0\xff\xff"  # CHS end (max)
        mbr[446 + 8:446 + 12] = struct.pack("<I", 1)              # LBA start
        mbr[446 + 12:446 + 16] = struct.pack("<I", disk_sectors - 1)  # LBA count
        
        # Ensure 0x55AA signature
        mbr[510] = 0x55
        mbr[511] = 0xAA
        
        f.seek(0)
        f.write(bytes(mbr))
        f.flush()
        os.fsync(f.fileno())
    
    print("Protective MBR written (single 0xEE entry, boot code preserved)")
    
    # Verify
    with open(disk_path, "rb") as f:
        f.seek(446)
        entry = f.read(16)
        print(f"\nVerification:")
        print(f"  MBR entry 0 type: 0x{entry[4]:02x} (expected: 0xee)")
        print(f"  MBR entry 0 LBA start: {struct.unpack('<I', entry[8:12])[0]}")
        print(f"  MBR entry 0 LBA count: {struct.unpack('<I', entry[12:16])[0]}")
        
        f.seek(510)
        sig = f.read(2)
        print(f"  MBR signature: {sig.hex()} (expected: 55aa)")
        
        if entry[4] == 0xEE and sig == b'\x55\xaa':
            print("  PASS: Protective MBR is correct")
            return True
        else:
            print("  FAIL: Protective MBR is incorrect")
            return False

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
    
    success = write_protective_mbr(disk_path)
    sys.exit(0 if success else 1)