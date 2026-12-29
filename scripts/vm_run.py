#!/usr/bin/env python3
"""Launch the Portable Home OS image with a serial log and monitor socket."""
from __future__ import annotations

import argparse
import os
import subprocess
from pathlib import Path


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--disk", default="output/alpine-ram.img")
    parser.add_argument("--log", default="output/vm-serial.log")
    parser.add_argument("--serial-port", type=int, default=5555)
    parser.add_argument("--monitor-port", type=int, default=8888)
    args = parser.parse_args()

    root = Path(__file__).resolve().parent.parent
    qemu = Path(os.environ.get("QEMU", r"C:\Program files\qemu\qemu-system-x86_64.exe"))
    disk = (root / args.disk).resolve()
    log = (root / args.log).resolve()
    log.parent.mkdir(parents=True, exist_ok=True)
    if not qemu.exists():
        raise SystemExit(f"QEMU not found: {qemu}")
    if not disk.exists():
        raise SystemExit(f"Disk image not found: {disk}")

    cmd = [
        str(qemu), "-machine", "q35", "-accel", "tcg", "-m", "2048", "-smp", "2",
        "-drive", "if=none,format=raw,file=" + str(disk).replace("\\", "/") + ",id=disk0",
        "-device", "ide-hd,bus=ide.0,unit=0,drive=disk0,bootindex=0",
        "-netdev", "user,id=n0", "-device", "virtio-net-pci,netdev=n0",
        "-chardev", f"socket,id=s0,host=127.0.0.1,port={args.serial_port},server=on,wait=off,logfile={log}",
        "-serial", "chardev:s0",
        "-monitor", f"tcp:127.0.0.1:{args.monitor_port},server,nowait",
        "-display", "none",
    ]
    print("Launching:", " ".join(cmd))
    return subprocess.call(cmd)


if __name__ == "__main__":
    raise SystemExit(main())
