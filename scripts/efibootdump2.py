#!/usr/bin/env python3
"""efibootdump2.py — proper EDK2 XBOX-style variable-store dump (QEMU ovmf vars.fd).

Layout: raw FD @0x0 = FV header (512B). Inside FV: file-type 0x0E = SYSTEM_STORE_INFO
(store header: format/state/size), file-type 0x0F = SYSTEM_STORE_DATA (bootup alloc area).
Variable entries live in the data area: NORMAL_VAR_HEADER = UINT16 StartOfBlock(0x55AA)
+ UINT8 Reserved1 + UINT8 State(0x3F/0xFE/0x7F/0xFF) + GUID + UINT32 Attributes
+ CHAR16 name\0 + data + 0x55AA-walk. Authenticated vars use a different header
(StartOfBlock 0x55AA? no: auth uses EFI_authenticated_variable, StartOfBlock=0x55AA? they
start with a UINT32? — we scan both signatures).
"""
import struct, sys

path = sys.argv[1] if len(sys.argv) > 1 else r"boot/efivars/ovsec-boot.fd"
blob = open(path, "rb").read()
print(f"file: {path}  {len(blob)} bytes")

# locate FV within FD: FV header signature GUID at 0x10 = 8B7E7A0C... for normal FV
FV_SIG = bytes.fromhex("0c5b4d375e2cbf4bb7ff8891b7ddd3c3")
off = blob.find(FV_SIG)
print("FV header at", hex(off) if off >= 0 else "NOT FOUND (data area may be erased/blank)")
if off < 0:
    sys.exit(0)

# scan the whole blob after FV header for variable entries
def scan(blob):
    out = []
    i = 0
    n = len(blob)
    while i + 26 < n:
        if blob[i] == 0x55 and blob[i+1] == 0xAA and blob[i+3] in (0x3F, 0xFE, 0x7F, 0xFF):
            guid = blob[i+4:i+20].hex()
            attrs = struct.unpack("<I", blob[i+20:i+24])[0]
            j = i + 24
            name = b""
            while j + 1 < n:
                if blob[j:j+2] == b"\x00\x00": break
                name += blob[j:j+2]; j += 2
                if len(name) > 512: break
            if name and len(name) % 2 == 0:
                try:
                    nm = name.decode("utf-16-le")
                    if all(32 <= ord(ch) < 127 for ch in nm):
                        out.append((i, guid, attrs, nm))
                        i += 24
                        continue
                except Exception:
                    pass
        i += 1
    return out

entries = scan(blob)
print(f"var entries found: {len(entries)}")
for off, guid, attrs, nm in entries:
    line = f"  {nm:<16} off={off:#08x} attrs={attrs:#010x} guid={guid[:8]}"
    if nm.startswith("Boot") and len(nm) == 7 and not nm[4:].isdigit() == False:
        pass
    print(line)

# detail Boot#### entries: parse LOAD_OPTION right after name
for off, guid, attrs, nm in entries:
    if len(nm) == 7 and nm.startswith("Boot") and nm[4:].isdigit():
        e = off + 24 + len(nm.encode("utf-16-le"))
        try:
            la, plen = struct.unpack("<II", blob[e:e+8])
            fp = blob[e+8:e+8+plen]
            desc = blob[e+8+plen:e+8+plen+128].split(b"\x00\x00")[0].decode("utf-16-le", errors="replace")
            print(f"\n{nm}: attr={la:#x} pathlen={plen} desc={desc!r}")
            print(f"  fp: {fp[:64].hex()}")
        except Exception as ex:
            print(nm, "parse fail", ex)
# BootOrder
for off, guid, attrs, nm in entries:
    if nm == "BootOrder":
        e = off + 24 + len(nm.encode("utf-16-le"))
        ln = struct.unpack("<I", blob[e:e+4])[0]
        codes = struct.unpack(f"<{ln//2}H", blob[e+4:e+4+ln])
        print("\nBootOrder:", " ".join(f"Boot{c:04x}" for c in codes))
