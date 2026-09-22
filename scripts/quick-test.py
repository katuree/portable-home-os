#!/usr/bin/env python3
"""Quick test: boot with esp-manual.img as the primary disk (pflash2)."""
import os, sys, subprocess, shutil, tempfile

ROOT = r"G:\Obsidian_Vaults\Mugen\Projects\portable-home-os"
ESP_IMG = os.path.join(ROOT, "output", "esp-manual.img")
BIOS = os.path.join(ROOT, "OVMF", "OVMF_CODE.fd")
VARS = os.path.join(ROOT, "OVMF", "OVMF_VARS.fd")
EFI_VARS = os.path.join(ROOT, "boot", "efivars")

# Ensure efivars dir
os.makedirs(EFI_VARS, exist_ok=True)
vars_file = os.path.join(EFI_VARS, "ovsec-quick.fd")
# Fresh vars
if os.path.exists(vars_file):
    os.remove(vars_file)
shutil.copy2(VARS, vars_file)

# Build QEMU command
cmd = [
    "qemu-system-x86_64",
    "-enable-kvm", "-machine", "q35",
    "-bios", BIOS,
    "-drive", f"if=pflash,format=raw,readonly=on,file={BIOS}",
    "-drive", f"if=pflash,format=raw,file={vars_file}",
    "-drive", f"format=raw,file={ESP_IMG}",
    "-device", "virtio-net-pci,netdev=net0",
    "-netdev", "user,id=net0,hostfwd=tcp::2222-:22,hostfwd=tcp::8080-:80",
    "-serial", f"file:{os.path.join(ROOT, 'output', 'quick-test.log')}",
    "-no-reboot", "-display", "none",
    "-m", "1G",
    "-timeout", "120",
]

print(f"QEMU cmd: {' '.join(cmd)}")
result = subprocess.run(cmd, timeout=180, capture_output=False)
print(f"Exit: {result.returncode}")

# Parse the log
log = open(os.path.join(ROOT, "output", "quick-test.log"), "r", errors="replace").read()
for line in log.split('\n'):
    if 'FS0' in line and ('Dir' in line or 'File' in line):
        print(f"FS0 line: {line.strip()}")
    if 'ls:' in line or 'File Not Found' in line:
        print(f"ERROR: {line.strip()}")
    if 'dir FS0' in line:
        print(f"CMD: {line.strip()}")
    if 'BLK' in line or 'HD(' in line or 'Mapping' in line:
        print(f"MAP: {line.strip()}")
    if 'Boot' in line and ('Found' in line or 'Failed' in line):
        print(f"BOOT: {line.strip()}")
    if 'Shell>' in line:
        print(line)
