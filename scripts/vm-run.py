#!/usr/bin/env python3
"""Start the Portable Home OS VM as a detached QEMU process."""
from __future__ import annotations

import os
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
QEMU = Path(os.environ.get("QEMU", r"C:\Program files\qemu\qemu-system-x86_64.exe"))
DISK = (ROOT / "output" / "alpine-ram.img").resolve()
LOG = (ROOT / "output" / "vm-run-serial.log").resolve()

if not QEMU.exists():
    raise SystemExit(f"QEMU not found: {QEMU}")
if not DISK.exists():
    raise SystemExit(f"Disk image not found: {DISK}")
LOG.parent.mkdir(parents=True, exist_ok=True)
cmd = [
    str(QEMU), "-machine", "q35", "-accel", "tcg", "-m", "2048", "-smp", "2",
    "-drive", "if=none,format=raw,file=" + str(DISK).replace("\\", "/") + ",id=disk0",
    "-device", "ide-hd,bus=ide.0,unit=0,drive=disk0,bootindex=0",
    "-device", "virtio-gpu-pci", "-vga", "none", "-device", "virtio-tablet-pci",
    "-netdev", "user,id=n0", "-device", "virtio-net-pci,netdev=n0",
    "-chardev", f"socket,id=s0,host=127.0.0.1,port=5555,server=on,wait=off,logfile={LOG}",
    "-serial", "chardev:s0", "-monitor", "tcp:127.0.0.1:8888,server,nowait",
    "-display", "none",
]
print("Launching:", " ".join(cmd))
subprocess.Popen(cmd, creationflags=getattr(subprocess, "DETACHED_PROCESS", 0))
