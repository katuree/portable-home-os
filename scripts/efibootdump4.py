#!/usr/bin/env python3
"""efibootdump4.py — walk EDK2 FVTOSS area -> FV -> FV file headers -> variable store."""
import struct, sys

path = sys.argv[1] if len(sys.argv) > 1 else r"boot/efivars/ovsec-boot.fd"
blob = open(path, "rb").read()

# FVTOSS header at FD+0x0C (40 bytes): TotalFvLength, AvailableFvLength, Signature('TOSS'), Len
total_fv, avail_fv, sig, ln = struct.unpack("<QQ4sQ", blob[0x0C:0x34])
print(f"FVTOSS: total_fv={total_fv:#x} avail={avail_fv:#x} sig={sig!r} len={ln:#x}")

# walk FV headers starting at 0x30
pos = 0x30
fv_end = 0x30 + total_fv
FV_HDR_SIG = bytes.fromhex("0c5b4d375e2cbf4bb7ff8891b7ddd3c3")
fv_list = []
while pos + 0x30 <= len(blob):
    if blob[pos:pos+16] == FV_HDR_SIG:
        fvlen = struct.unpack("<Q", blob[pos+0x20:pos+0x28])[0]
        fv_list.append((pos, fvlen))
        print(f"FV header @ {pos:#x} len={fvlen:#x}")
        pos += 0x30
    else:
        pos += 4
print("FV headers found:", len(fv_list))

FV_FILE_SIG = bytes.fromhex("ff2253cfd24fe3489d4fc9d8fa86b2fc")
for fvh_off, fvh_len in fv_list:
    p = fvh_off + 0x30
    end = min(fvh_off + fvh_len, len(blob))
    while p + 24 <= end:
        if blob[p:p+16] == FV_FILE_SIG:
            size = int.from_bytes(blob[p+16:p+20], "little")
            ftype = blob[p+20]; state = blob[p+21]
            print(f"  FILE @{p:#08x} type={ftype:#04x} size={size:#x} state={state:#04x}")
            if ftype == 0x0E:  # STORE_INFO
                d = p + 24
                hdrsz, wq, rq, fmt = struct.unpack("<IIII", blob[d:d+16])
                print(f"    STORE_INFO hdr={hdrsz:#x} wq={wq:#x} rq={rq:#x} fmt={fmt:#x}")
            p += max(size, 4)
            p = (p + 3) & ~3
        else:
            p += 4

# variable store data region: after FV file header of type 0x0F
for fvh_off, fvh_len in fv_list:
    p = fvh_off + 0x30
    end = min(fvh_off + fvh_len, len(blob))
    while p + 24 <= end:
        if blob[p:p+16] == FV_FILE_SIG:
            size = int.from_bytes(blob[p+16:p+20], "little")
            ftype = blob[p+20]
            if ftype == 0x0F:
                store = blob[p+24:p+size]
                ents = []
                i = 0
                while i + 26 < len(store):
                    if store[i] == 0x55 and store[i+1] == 0xAA and store[i+3] in (0x3F, 0xFE, 0x7F):
                        nm = b""; j = i + 24
                        while j + 1 < len(store) and store[j:j+2] != b"\x00\x00":
                            nm += store[j:j+2]; j += 2
                            if len(nm) > 256: break
                        if nm and len(nm) % 2 == 0:
                            try:
                                name = nm.decode("utf-16-le")
                                if all(32 <= ord(c) < 127 for c in name):
                                    guid = store[i+4:i+20].hex()
                                    attrs = struct.unpack("<I", store[i+20:i+24])[0]
                                    ents.append((i, guid, attrs, name, j+2))
                                    i = j + 2
                                    continue
                            except Exception:
                                pass
                    i += 1
                print(f"    STORE_DATA: {len(store)} bytes, {len(ents)} vars")
                for i, guid, attrs, name, dstart in ents:
                    print(f"      {name:<16} attrs={attrs:#010x}")
                    if len(name) == 7 and name.startswith("Boot") and name[4:].isdigit():
                        d = store[dstart:dstart+256]
                        try:
                            la, plen = struct.unpack("<II", d[:8])
                            fp = d[8:8+plen]
                            desc = d[8+plen:8+plen+160].split(b"\x00\x00")[0].decode("utf-16-le", errors="replace")
                            print(f"         attr={la:#x} pathlen={plen} desc={desc!r}")
                            print(f"         path={fp[:80].hex()}")
                        except Exception as e:
                            print("         parse fail", e)
                    if name == "BootOrder":
                        d = store[dstart:dstart+8]
                        ln = struct.unpack("<I", d[:4])[0]
                        if 0 < ln < 64:
                            codes = struct.unpack(f"<{ln//2}H", store[dstart+4:dstart+4+ln])
                            print(f"         order={[f'Boot{c:04x}' for c in codes]}")
            p += max(size, 4)
            p = (p + 3) & ~3
        else:
            p += 4
