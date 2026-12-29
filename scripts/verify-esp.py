#!/usr/bin/env python3
"""Verify the ESP in a GPT or legacy-MBR disk image.

The verifier reads the partition table first, then walks the FAT32 filesystem
from the actual ESP start LBA. It does not modify the image.
"""
import os
import struct
import sys

SECTOR = 512
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
IMG = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "output", "alpine-ram.img")


def read_at(f, offset, size):
    f.seek(offset)
    data = f.read(size)
    if len(data) != size:
        raise RuntimeError(f"short read at {offset}: expected {size}, got {len(data)}")
    return data


def find_esp(f):
    mbr = read_at(f, 0, SECTOR)
    if mbr[510:512] != b"\x55\xAA":
        raise RuntimeError("invalid MBR signature")

    # GPT: primary partition entries begin at the LBA recorded in the header.
    if read_at(f, SECTOR, 8) == b"EFI PART":
        hdr = read_at(f, SECTOR, SECTOR)
        table_lba = struct.unpack_from("<Q", hdr, 72)[0]
        count = struct.unpack_from("<I", hdr, 80)[0]
        entry_size = struct.unpack_from("<I", hdr, 84)[0]
        esp_guid = bytes.fromhex("28732ac11ff8d211ba4b00a0c93ec93b")
        for i in range(count):
            entry = read_at(f, (table_lba * SECTOR) + i * entry_size, entry_size)
            if entry[:16] == b"\x00" * 16:
                continue
            if entry[:16] == esp_guid:
                start = struct.unpack_from("<Q", entry, 32)[0]
                end = struct.unpack_from("<Q", entry, 40)[0]
                return start, end - start + 1, "GPT"
        raise RuntimeError("GPT contains no EFI System partition")

    # Legacy MBR fallback.
    for i in range(4):
        entry = mbr[446 + i * 16:462 + i * 16]
        if entry[4] in (0xEF, 0x0C, 0x0B):
            start, size = struct.unpack_from("<II", entry, 8)
            return start, size, "MBR"
    raise RuntimeError("no ESP-like partition found")


def main():
    with open(IMG, "rb") as f:
        p1_start, p1_sectors, table_kind = find_esp(f)
        p1_offset = p1_start * SECTOR
        bpb = read_at(f, p1_offset, SECTOR)
        if bpb[510:512] != b"\x55\xAA":
            raise RuntimeError("ESP boot-sector signature is invalid")
        if bpb[82:90] != b"FAT32   ":
            raise RuntimeError(f"ESP is not FAT32: fs type={bpb[82:90]!r}")

        bytes_per_sector = struct.unpack_from("<H", bpb, 11)[0]
        sectors_per_cluster = bpb[13]
        reserved = struct.unpack_from("<H", bpb, 14)[0]
        fats = bpb[16]
        sectors_per_fat = struct.unpack_from("<I", bpb, 36)[0]
        root_cluster = struct.unpack_from("<I", bpb, 44)[0]
        fsinfo_sector = struct.unpack_from("<H", bpb, 48)[0]
        total_sectors = struct.unpack_from("<I", bpb, 32)[0]

        if bytes_per_sector != SECTOR:
            raise RuntimeError(f"unsupported sector size {bytes_per_sector}")
        if sectors_per_cluster == 0 or root_cluster < 2:
            raise RuntimeError(f"invalid FAT32 geometry/root cluster: spc={sectors_per_cluster}, root={root_cluster}")
        if total_sectors > p1_sectors:
            raise RuntimeError(f"FAT32 declares {total_sectors} sectors, partition has {p1_sectors}")

        data_sector = reserved + fats * sectors_per_fat
        fat_offset = p1_offset + reserved * SECTOR
        data_offset = p1_offset + data_sector * SECTOR
        fat_bytes = sectors_per_fat * SECTOR
        fat1 = read_at(f, fat_offset, fat_bytes)
        fat2 = read_at(f, fat_offset + fat_bytes, fat_bytes)
        if fat1 != fat2:
            raise RuntimeError("FAT1 and FAT2 differ")

        fsinfo = read_at(f, p1_offset + fsinfo_sector * SECTOR, SECTOR)
        if fsinfo[:4] != struct.pack("<I", 0x41615252):
            raise RuntimeError("invalid FSInfo lead signature")

        def fat_next(cluster):
            off = cluster * 4
            if off + 4 > len(fat1):
                raise RuntimeError(f"FAT cluster {cluster} is out of range")
            return struct.unpack_from("<I", fat1, off)[0] & 0x0FFFFFFF

        def cluster_offset(cluster):
            if cluster < 2:
                raise RuntimeError(f"invalid cluster {cluster}")
            return data_offset + (cluster - 2) * sectors_per_cluster * SECTOR

        def read_chain(start, size=None):
            chunks = []
            cluster = start
            seen = set()
            while cluster < 0x0FFFFFF8:
                if cluster in seen:
                    raise RuntimeError(f"FAT cycle at cluster {cluster}")
                seen.add(cluster)
                chunks.append(read_at(f, cluster_offset(cluster), sectors_per_cluster * SECTOR))
                cluster = fat_next(cluster)
                if len(seen) > 100000:
                    raise RuntimeError("FAT chain exceeds safety limit")
            blob = b"".join(chunks)
            return blob if size is None else blob[:size]

        def parse_dir(start, path):
            blob = read_chain(start)
            result = []
            for off in range(0, len(blob) - 31, 32):
                entry = blob[off:off + 32]
                if entry[0] == 0x00:
                    break
                if entry[0] in (0x05, 0xE5) or entry[11] == 0x0F:
                    continue
                # mkfs-style FAT entries for . and .. are sometimes padded
                # non-canonically; identify them from the raw first bytes.
                if entry[0] == 0x2E and entry[1] in (0x20, 0x2E):
                    continue
                name = entry[:8].decode("ascii", "replace").rstrip(" \x00")
                ext = entry[8:11].decode("ascii", "replace").rstrip(" ")
                full = name + (("." + ext) if ext else "")
                if full in (".", ".."):
                    continue
                attr = entry[11]
                high = struct.unpack_from("<H", entry, 20)[0]
                low = struct.unpack_from("<H", entry, 26)[0]
                cluster = (high << 16) | low
                size = struct.unpack_from("<I", entry, 28)[0]
                result.append((path + "/" + full, attr, cluster, size))
            return result

        tree = []
        pending = [("", root_cluster)]
        while pending:
            path, cluster = pending.pop(0)
            for item in parse_dir(cluster, path):
                tree.append(item)
                name, attr, child, _ = item
                if attr & 0x10:
                    pending.append((name, child))

        efi = next((item for item in tree if item[0].upper() == "/EFI/BOOT/BOOTX64.EFI"), None)
        if efi is None:
            raise RuntimeError("/EFI/BOOT/BOOTX64.EFI is missing")
        efi_data = read_chain(efi[2], efi[3])
        if efi_data[:2] != b"MZ":
            raise RuntimeError("BOOTX64.EFI does not have an MZ header")

        print(f"p1: table={table_kind} start={p1_start} sectors={p1_sectors}")
        print(f"FAT32: spc={sectors_per_cluster} reserved={reserved} fats={fats} spfat={sectors_per_fat} root_cl={root_cluster}")
        print(f"FAT1==FAT2: {fat1 == fat2}")
        print("TREE:")
        for name, attr, cluster, size in tree:
            print(f"  {name} attr={attr:#04x} cluster={cluster} size={size}")
        print(f"BOOTX64.EFI: MZ=True size={efi[3]}")
        print("RESULT: PASS — ESP is valid FAT32 and has /EFI/BOOT/BOOTX64.EFI")


if __name__ == "__main__":
    try:
        main()
    except (OSError, RuntimeError, struct.error) as exc:
        print(f"RESULT: FAIL — {exc}")
        sys.exit(1)
