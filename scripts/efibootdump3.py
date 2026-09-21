#!/usr/bin/env python3
"""efibootdump3.py — walk EDK2 FV file headers in the QEMU vars FD, extract the
SYSTEM_STORE_DATA region, and dump Boot#### variables with their device paths."""
import struct, sys

path = sys.argv[1] if len(sys.argv) > 1 else r"boot/efivars/ovsec-boot.fd"
blob = open(path, "rb").read()
print(f"file: {path} {len(blob)} bytes")

# FV header lives at 0x10 (GUID 8d2bf1ff-...), FvLength at +0x18 (8 bytes)
fv_off = 0x10
fv_len = struct.unpack("<Q", blob[fv_off+0x18: fv_off+0x20])[0]
print(f"FV length field: {fv_len:#x}")
# file entries start right after FV header (48 bytes typically -> 0x10+0x30=0x40)
FV_FILE_SIG = bytes.fromhex("ff2253cfd24fe3489d4fc9d8fa86b2fc")
pos = fv_off + 0x30
files = []
while pos + 24 <= min(len(blob), fv_off + fv_len if fv_off+fv_len < len(blob) else len(blob)):
    hdr = blob[pos:pos+24]
    if len(hdr) < 24: break
    sig = hdr[:16]
    if sig == FV_FILE_SIG:
        size = struct.unpack("<I", hdr[16:19] + b"\x00")[0] | (hdr[19] << 24)
        ftype = hdr[20]
        state = hdr[21]
        files.append((pos, ftype, size, state))
        pos += max(size, 4)
        pos = (pos + 3) & ~3
    else:
        pos += 4
print("FV files:", [(hex(a), f"t={b}", hex(c)) for a, b, c, d in files])

# SYSTEM_STORE_INFO (type 0x0E): parse header_size, write_queue_start, read_queue_size, format
for fpos, ftype, fsize, fstate in files:
    data_off = fpos + 24
    if ftype == 0x0E:
        hdrsz, wq, rq, fmt = struct.unpack("<IIII", blob[data_off:data_off+16])
        print(f"STORE_INFO hdr_size={hdrsz} write_queue={wq} read_queue={rq} format={fmt}")
    if ftype == 0x0F:
        store = blob[data_off: fpos + fsize]
        print(f"STORE_DATA bytes={len(store)}")
        # scan var entries in store
        i = 0
        ents = []
        while i + 26 < len(store):
            if store[i] == 0x55 and store[i+1] == 0xAA and store[i+3] in (0x3F, 0xFE, 0x7F, 0xFF):
                guid = store[i+4:i+20].hex()
                attrs = struct.unpack("<I", store[i+20:i+24])[0]
                j = i + 24; name = b""
                while j + 1 < len(store) and store[j:j+2] != b"\x00\x00":
                    name += store[j:j+2]; j += 2
                    if len(name) > 256: break
                if name and len(name) % 2 == 0:
                    try:
                        nm = name.decode("utf-16-le")
                        if all(32 <= ord(ch) < 127 for ch in nm):
                            ents.append((i, guid, attrs, nm, j + 2))
                            i = j + 2
                            continue
                    except Exception:
                        pass
            i += 1
        print(f"var entries: {len(ents)}")
        for i, guid, attrs, nm, dstart in ents:
            print(f"  {nm:<12} attrs={attrs:#010x} guid={guid[:8]}… data@{dstart:#x}")
            if len(nm) == 7 and nm.startswith("Boot") and nm[4:].isdigit():
                la, plen = struct.unpack("<II", store[dstart:dstart+8])
                fp = store[dstart+8:dstart+8+plen]
                desc = store[dstart+8+plen:dstart+8+plen+160].split(b"\x00\x00")[0].decode("utf-16-le", errors="replace")
                print(f"     LOAD_OPTION attr={la:#x} pathlen={plen}")
                print(f"     path={fp.hex()}")
                print(f"     desc={desc!r}")
            if nm == "BootOrder":
                ln = struct.unpack("<I", store[dstart:dstart+4])[0]
                codes = struct.unpack(f"<{ln//2}H", store[dstart+4:dstart+4+ln])
                print(f"     order={[f'Boot{c:04x}' for c in codes]}")
