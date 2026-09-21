#!/usr/bin/env python3
"""efibootdump.py — dump Boot#### variables from the fresh OVMF vars copy, read-only."""
import struct, sys

path = sys.argv[1] if len(sys.argv) > 1 else r"boot/efivars/ovsec-boot.fd"
blob = open(path, "rb").read()
print(f"vars fd: {len(blob)} bytes")

# EDK2 variable store: 40-byte header, then FV header, then variable entries.
# Simplest robust approach: scan for 0x55 0xAA 0x55 0xEE auth-info header (NORMAL vars:
# NORMAL_VAR_HEADER = start-id 0x55AA(2) state(2)=0x3F3F/0xFE3F ... then guid, attr, name)
# Instead, scan for UTF-16 "Boot0000"-style names preceded by GUID+attrs.
def find_vars(blob):
    # normal (non-auth) var header: UINT16 StartOfBlock=0x55AA; UINT8 Reserved1=0;
    # UINT8 State; EFI_GUID Guid; UINT32 Attributes; then CHAR16 name; then data; UINT8[] WalkToEnd
    out = []
    i = 0
    while i + 26 < len(blob):
        if blob[i] == 0x55 and blob[i+1] == 0xAA and blob[i+3] in (0x3F, 0xFE, 0x7F, 0xFF):
            guid = blob[i+4:i+20]
            attrs = struct.unpack("<I", blob[i+20:i+24])[0]
            # name starts at i+24, CHAR16 until null
            name = b""
            j = i + 24
            while j + 1 < len(blob):
                ch = blob[j:j+2]
                if ch == b"\x00\x00": break
                name += ch
                j += 2
                if len(name) > 1024: break
            try:
                nm = name.decode("utf-16-le")
            except Exception:
                nm = repr(name)
            if 0 < len(nm) < 64:
                out.append((i, hex(guid.hex()), attrs, nm))
                i += 24
            else:
                i += 2
        else:
            i += 1
    return out

vars_found = find_vars(blob)
boot_vars = [v for v in vars_found if v[3].startswith("Boot") and len(v[3]) == 7 and v[3][4:].isalnum()]
order_vars = [v for v in vars_found if v[3].startswith("BootOrder")]
print(f"total scanned var-like entries: {len(vars_found)}")
for off, guid, attrs, nm in vars_found:
    if nm.startswith(("Boot", "Order", "Driver")):
        print(f"  off={off:#x} guid={guid} attrs={attrs:#x} name={nm}")
        if nm.startswith("Boot") and len(nm) == 7:
            # parse the LOAD_OPTION data following the name
            hdr_end = off + 24 + len(nm.encode("utf-16-le"))
            # data begins right after name; LOAD_OPTION: UINT32 attr, UINT32 pathlen, FILEPATH, CHAR16 desc
            try:
                la = struct.unpack("<I", blob[hdr_end:hdr_end+4])[0]
                plen = struct.unpack("<I", blob[hdr_end+4:hdr_end+8])[0]
                fp = blob[hdr_end+8:hdr_end+8+plen]
                desc_off = hdr_end + 8 + plen
                desc = blob[desc_off:desc_off+128].split(b"\x00\x00")[0].decode("utf-16-le", errors="replace")
                print(f"    LOAD_OPTION attr={la:#x} pathlen={plen}")
                print(f"    filepath bytes: {fp[:48].hex()}")
                print(f"    desc: {desc!r}")
            except Exception as e:
                print("    parse err:", e)
