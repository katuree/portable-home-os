#!/usr/bin/env python3
"""Repair a missing or corrupt backup GPT header and entry array.

This script preserves the primary GPT and partition entries. It reconstructs
only the backup entry array and backup header from the primary GPT metadata.

Usage:
  python scripts/fix_backup_gpt.py [path/to/alpine-ram.img]
"""
import os
import struct
import sys
import zlib

SECTOR = 512
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
DISK = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "output", "alpine-ram.img")


def crc(data):
    return zlib.crc32(data) & 0xFFFFFFFF


def read_at(f, offset, size):
    f.seek(offset)
    data = f.read(size)
    if len(data) != size:
        raise RuntimeError(f"short read at {offset}: expected {size}, got {len(data)}")
    return data


def main():
    size = os.path.getsize(DISK)
    if size % SECTOR:
        raise RuntimeError("image size is not sector-aligned")
    total = size // SECTOR

    with open(DISK, "rb") as f:
        primary = read_at(f, SECTOR, SECTOR)
        if primary[:8] != b"EFI PART":
            raise RuntimeError("primary GPT signature is missing")
        header_size = struct.unpack_from("<I", primary, 12)[0]
        if header_size != 92:
            raise RuntimeError(f"unsupported GPT header size {header_size}")
        my_lba = struct.unpack_from("<Q", primary, 24)[0]
        alt_lba = struct.unpack_from("<Q", primary, 32)[0]
        table_lba = struct.unpack_from("<Q", primary, 72)[0]
        count = struct.unpack_from("<I", primary, 80)[0]
        entry_size = struct.unpack_from("<I", primary, 84)[0]
        if my_lba != 1 or alt_lba != total - 1:
            raise RuntimeError(f"unexpected GPT LBAs: MyLBA={my_lba}, AlternateLBA={alt_lba}, expected {total - 1}")
        if entry_size < 128 or count == 0:
            raise RuntimeError("invalid partition-entry geometry")
        entry_bytes = count * entry_size
        entry_sectors = (entry_bytes + SECTOR - 1) // SECTOR
        entries = read_at(f, table_lba * SECTOR, entry_bytes)

    backup_table_lba = alt_lba - entry_sectors
    backup_entries = entries + b"\x00" * (entry_sectors * SECTOR - len(entries))
    entries_crc = crc(entries)

    backup = bytearray(SECTOR)
    backup[:8] = b"EFI PART"
    struct.pack_into("<I", backup, 8, struct.unpack_from("<I", primary, 8)[0])
    struct.pack_into("<I", backup, 12, header_size)
    struct.pack_into("<Q", backup, 24, alt_lba)
    struct.pack_into("<Q", backup, 32, my_lba)
    backup[40:72] = primary[40:72]
    struct.pack_into("<Q", backup, 72, backup_table_lba)
    struct.pack_into("<I", backup, 80, count)
    struct.pack_into("<I", backup, 84, entry_size)
    struct.pack_into("<I", backup, 88, entries_crc)
    struct.pack_into("<I", backup, 16, 0)
    struct.pack_into("<I", backup, 16, crc(bytes(backup[:header_size])))

    with open(DISK, "r+b") as f:
        f.seek(backup_table_lba * SECTOR)
        f.write(backup_entries)
        f.seek(alt_lba * SECTOR)
        f.write(backup)
        f.flush()
        os.fsync(f.fileno())

    with open(DISK, "rb") as f:
        check_entries = read_at(f, backup_table_lba * SECTOR, entry_bytes)
        check_header = read_at(f, alt_lba * SECTOR, SECTOR)
    if check_entries != entries or check_header[:8] != b"EFI PART":
        raise RuntimeError("backup GPT readback verification failed")
    print(f"Repaired backup GPT: header LBA={alt_lba}, entry-array LBA={backup_table_lba}")
    print(f"Entry-array CRC32=0x{entries_crc:08X}, header CRC32=0x{struct.unpack_from('<I', check_header, 16)[0]:08X}")


if __name__ == "__main__":
    try:
        main()
    except (OSError, RuntimeError, struct.error) as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        sys.exit(1)
