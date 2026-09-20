#!/bin/bash
# matrix-uefi-fallback.sh — for UEFI combos where OVMF's stale NVRAM doesn't
# boot the disk automatically: drop to the EFI shell and launch the loader.
# Run while a UEFI combo VM is up (boot-matrix.sh leaves it running).
set -uo pipefail
cd "$(cd "$(dirname "$0")/.." && pwd -W)"
python - <<'EOF'
import importlib.util, time
spec=importlib.util.spec_from_file_location("sr","scripts/serial-run.py")
sr=importlib.util.module_from_spec(spec); spec.loader.exec_module(sr)
def send(cmd, wait=12, settle=5):
    s=sr.connect(); sr.drain(s,0.5,0.3)
    s.sendall((cmd+"\r").encode())
    o=sr.drain(s, wait, settle); s.close(); return o
print("PRE:", send("", wait=3)[-200:])
# EFI shell: pick FS0 (the ESP) and boot the EFI loader manually
print(send("fs0:", wait=5))
print(send("ls", wait=6)[-300:])
print(send("\\EFI\\ALPINE\\GRUBX64.EFI", wait=30, settle=15)[-300:])
EOF
