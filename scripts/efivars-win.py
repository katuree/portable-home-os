#!/usr/bin/env python3
"""efivars-win.py — dump EDK2 variable-store entries from a QEMU/OVMF vars FD.

Store layout (per EDK2 PhysicalStore): each variable is
  UINT16 StartOfBlock(0x55AA) | UINT8 Reserved1 | UINT8 State | EFI_GUID | UINT32 Attributes
  | CHAR16 Name\0 | data... | 0x55AA 0xAA55 walk marker
"""
import struct, sys

path = sys.argv[1] if len(sys.argv) > 1 else r"boot/efivars/ovsec-boot.fd"
blob = open(path, "rb").read()

def utf16z(data):
    j = 0; out = b""
    while j + 1 < len(data):
        if data[j:j+2] == b"\x00\x00": return out, j + 2
        out += data[j:j+2]; j += 2
        if len(out) > 512: return None, 0
    return None, 0

ents = []
i = 0
while i + 26 < len(blob):
    if blob[i] == 0x55 and blob[i+1] == 0xAA and blob[i+2] == 0x00 and blob[i+3] in (0x3F, 0xFE, 0x7F, 0xFF):
        nm, consumed = utf16z(blob[i+24:i+24+512])
        if nm is not None and len(nm) and len(nm) % 2 == 0:
            try:
                name = nm.decode("utf-16-le")
                if all(32 <= ord(c) < 127 for c in name):
                    guid = blob[i+4:i+20].hex()
                    attrs = struct.unpack("<I", blob[i+20:i+24])[0]
                    ents.append((i, guid, attrs, name, i + 24 + consumed))
                    i += 24 + consumed
                    continue
            except Exception:
                pass
    i += 1

print(f"{path}: {len(blob)} bytes, {len(ents)} variable entries")
BOOT_GUID = "88c841e6"  # Boot#### variables share the Boot guide prefix
for i, guid, attrs, name, dstart in ents:
    print(f"  {name:<16} state={blob[i+3]:#04x} attrs={attrs:#010x}")
    data = blob[dstart:dstart+512]
    if name.startswith("Boot") and len(name) == 7 and name[4:].isdigit():
        la, plen = struct.unpack("<II", data[:8])
        fp = data[8:8+plen]
        desc = data[8+plen:8+plen+160].split(b"\x00\x00")[0].decode("utf-16-le", errors="replace")
        print(f"     loadattr={la:#x} pathlen={plen} desc={desc!r}")
        print(f"     path={fp.hex()}")
    elif name == "BootOrder":
        ln = struct.unpack("<I", data[:4])[0]
        if 0 < ln < 64:
            codes = struct.unpack(f"<{ln//2}H", data[4:4+ln])
            print(f"     order={[f'Boot{c:04x}' for c in codes]}")
