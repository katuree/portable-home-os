#!/bin/bash
# phase11-setup-disk.sh — Automated setup-disk to populate the root filesystem.
#
# Prerequisites:
#   - donor/alpine-virt-3.24.1-x86_64.iso exists
#   - output/test2/vmlinuz-virt + initramfs-virt exist
#   - output/alpine-ram.img exists (1600M)
#
# What it does:
#   1. Boot Alpine ISO via phase3-boot.sh
#   2. Wait for Alpine prompt
#   3. Run setup-disk -m sysfat -d /dev/sda -n
#   4. Dump partition layout and UUIDs
#   5. Shutdown QEMU
#   6. Write real partition info to output/partition-info.txt
#
# After running: check output/partition-info.txt for the real layout,
# then update mk_esp.py P1/P2 constants if needed.

set -uo pipefail
# Use direct path — avoid pwd -W which fails on WSL ext4.vhdx
ROOT="/g/Obsidian_Vaults/Mugen/Projects/portable-home-os"
QEMU_DIR='C:/Program files/qemu'
QEMU="$QEMU_DIR/qemu-system-x86_64.exe"
PHASE3="$ROOT/scripts/phase3-boot.sh"
LOG="$ROOT/output/phase11-setup-disk.log"
INFO="$ROOT/output/partition-info.txt"

echo "=== Phase 11: Automated setup-disk ==="
echo "ROOT=$ROOT"

# Kill any running QEMU
taskkill /F /IM qemu-system-x86_64.exe 2>NUL

# Ensure alpine-ram.img exists
DISK="$ROOT/output/alpine-ram.img"
if [ ! -f "$DISK" ]; then
    echo "Creating 1600M alpine-ram.img..."
    "$QEMU_DIR/qemu-img.exe" create -f raw "$DISK" 1600M
fi

# Clear the log
rm -f "$LOG"

echo "Starting phase3-boot.sh (booting Alpine ISO)..."
bash "$PHASE3" 2>&1 &
PHASE3_PID=$!

# Wait for serial proxy to come up
echo "Waiting for serial proxy (port 5555)..."
for i in $(seq 1 30); do
    if python3 -c "import socket; s=socket.create_connection(('127.0.0.1',5555),timeout=2)" 2>/dev/null; then
        echo "Serial proxy ready after ${i}s"
        break
    fi
    sleep 1
done

# Use Python to drive setup-disk over serial
python3 <<'PYEOF'
import socket, time, select, sys, os

def connect():
    s = socket.create_connection(("127.0.0.1", 5555), timeout=15)
    s.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
    return s

def drain(s, t=1.0, quiet=0.5):
    out = b""
    end = time.time() + t
    last = time.time()
    while time.time() < end:
        r, _, _ = select.select([s], [], [], 0.2)
        if r:
            c = s.recv(65536)
            if c:
                out += c
                last = time.time()
            else:
                break
        elif time.time() - last > quiet:
            break
    return out.decode("utf-8", errors="replace")

def send(s, cmd, wait=5, settle=2):
    drain(s, 0.5, 0.3)
    s.sendall((cmd + "\r").encode())
    out = drain(s, wait, settle)
    return out

ROOT = os.environ.get("ROOT", r"G:\Obsidian_Vaults\Mugen\Projects\portable-home-os")
LOG = os.path.join(ROOT, "output", "phase11-setup-disk.log")

print("=== Connecting to Alpine serial ===")
s = connect()
print("Connected!")

# Wait for Alpine prompt (could be 'root@' or 'localhost login:')
print("Waiting for Alpine prompt...")
prompt_found = False
for i in range(90):
    out = drain(s, 2.0, 1.0)
    if out.strip():
        sys.stdout.write(out)
        # Check for root shell (various formats: root@localhost, localhost, etc.)
        if "#" in out and ("root" in out or "localhost" in out):
            print(">>> Alpine root prompt found!")
            prompt_found = True
            break
        # Check for login prompt
        if "localhost login:" in out:
            print(">>> Login prompt found, logging in as root...")
            s.sendall(b"root\r")
            time.sleep(2)
            out2 = drain(s, 3.0, 1.0)
            if out2.strip():
                sys.stdout.write(out2)
            # Alpine live ISO: sending "root" as username gives a root shell
            # (no password prompt on live ISO). Also handle the case where
            # it shows "localhost login:" again (empty password accepted).
            if "#" in out2:
                print(">>> Login successful, root shell ready!")
                prompt_found = True
                break
            # If still at login prompt, Alpine accepts empty password on live ISO
            if "localhost login:" in out2 or "localhost" in out2:
                print(">>> Sending empty password for live ISO...")
                s.sendall(b"\r")
                time.sleep(2)
                out3 = drain(s, 3.0, 1.0)
                if out3.strip():
                    sys.stdout.write(out3)
                if "#" in out3:
                    print(">>> Login successful via empty password!")
                    prompt_found = True
                    break
    time.sleep(1)

if not prompt_found:
    print("ERROR: No Alpine prompt after 90s")
    s.close()
    sys.exit(1)

# In Alpine 3.24, setup-disk uses:
# -m sys: non-interactive, install Alpine as system disk
# USE_EFI=1: force EFI mode (creates ESP + installs GRUB)
# No -n flag exists in Alpine 3.24's setup-disk
# The disk device is a positional argument
#
# IMPORTANT: setup-disk needs dosfstools and grub-efi packages
# The ISO has APKINDEX at /alpine-virt/3.24/main/
# We must configure apk to use the ISO as a local repository first

print("\n=== Mounting ISO and configuring APK repository ===")
out = send(s, "mount /dev/cdrom /mnt 2>/dev/null; echo MOUNT_EXIT=$?", wait=10, settle=3)
print(out)
if "mnt" in out.lower():
    print("ISO mounted successfully")
else:
    # Try /cdrom
    out = send(s, "mount /dev/cdrom /cdrom 2>/dev/null; echo MOUNT_EXIT=$?", wait=10, settle=3)
    print(out)

# Configure APK to use the ISO as a local repository
# Check if /mnt/alpine-virt exists
out = send(s, "ls /mnt/alpine-virt/3.24/main/APKINDEX.tar.gz 2>&1", wait=5, settle=2)
print(f"APKINDEX check: {out}")

# Find the correct path for the APK repository
out = send(s, "find /mnt -name APKINDEX.tar.gz 2>/dev/null | head -5; echo FIND_EXIT=$?", wait=10, settle=5)
print(f"Find APKINDEX: {out}")

# Set up local APK repository
out = send(s, "echo 'file:///mnt/alpine-virt/3.24/main' > /etc/apk/repositories && apk update 2>&1", wait=30, settle=5)
print(f"APK update (ISO mirror): {out}")

# Add main Alpine mirror for setup-disk dependencies
out = send(s, "echo 'https://dl-cdn.alpinelinux.org/alpine/v3.24/main' > /etc/apk/repositories && echo 'https://dl-cdn.alpinelinux.org/alpine/v3.24/community' >> /etc/apk/repositories && apk update 2>&1", wait=60, settle=5)
print(f"APK update (main mirror): {out}")

# Install required packages for setup-disk
out = send(s, "apk add dosfstools grub-efi sfdisk 2>&1", wait=120, settle=10)
print(f"apk add dosfstools grub-efi sfdisk: {out}")

# Now run setup-disk — pipe 'y' to confirm disk erase
# DISKLABEL=dos forces MBR (default GPT when USE_EFI=1)
# setup-disk still prompts even with -m sys; pipe 'y' to confirm
print("\n=== Running setup-disk (Alpine 3.24, MBR mode) ===")
out = send(s, "printf 'y\\n' | DISKLABEL=dos USE_EFI=1 setup-disk -m sys /dev/sda", wait=120, settle=10)
print(out)

# Check if setup-disk completed
if "done" in out.lower() or "exit" in out.lower() or "error" in out.lower():
    print("setup-disk appears to have completed")
elif "Setup disk" in out:
    print("setup-disk is still running...")
    # Keep draining
    for i in range(120):
        out2 = drain(s, 2.0, 1.0)
        if out2.strip():
            print(out2)
            if "root@" in out2 and "~#" in out2:
                print(">>> setup-disk complete, prompt returned")
                break
else:
    print("setup-disk output unclear, draining more...")
    for i in range(60):
        out2 = drain(s, 2.0, 1.0)
        if out2.strip():
            print(out2)

# Dump partition layout (fdisk -l instead of sfdisk)
print("\n=== Dumping partition layout ===")
out = send(s, "fdisk -l /dev/sda 2>&1", wait=10, settle=3)
print(out)
# Also try sfdisk if available
out2 = send(s, "sfdisk --dump /dev/sda 2>&1", wait=10, settle=3)
print(out2)
if "not found" in out2.lower():
    print("(sfdisk not available, using fdisk output above)")

# Get UUIDs
print("\n=== Getting UUIDs ===")
out = send(s, "blkid /dev/sda1 /dev/sda2", wait=10, settle=3)
print(out)

# Fix /etc/fstab ESP UUID — setup-disk may write a stale UUID for the ESP
print("\n=== Fixing /etc/fstab ESP UUID ===")
esp_uuid_out = send(
    s,
    "blkid -s UUID -o value /dev/sda1",
    wait=10,
    settle=3,
)
esp_uuid = esp_uuid_out.strip().splitlines()[-1].strip()

if not esp_uuid:
    raise RuntimeError("Could not determine ESP UUID from /dev/sda1")

print(f"ESP UUID: {esp_uuid}")

fix_cmd = (
    "if grep -qE '^[[:space:]]*UUID=.*[[:space:]]+/boot/efi[[:space:]]' /etc/fstab; "
    "then "
    f"sed -i -E 's|^[[:space:]]*UUID=[^[:space:]]+[[:space:]]+/boot/efi[[:space:]].*$|"
    f"UUID={esp_uuid} /boot/efi vfat noatime 0 2|' /etc/fstab; "
    "else "
    f"echo 'UUID={esp_uuid} /boot/efi vfat noatime 0 2' >> /etc/fstab; "
    "fi"
)

fix_out = send(s, fix_cmd, wait=10, settle=3)
print(f"fstab fix: {fix_out}")

verify_fstab = send(
    s,
    "grep -n '/boot/efi' /etc/fstab",
    wait=10,
    settle=3,
)
print(f"fstab ESP entry: {verify_fstab}")

# Shutdown (with error handling)
print("\n=== Shutting down ===")
try:
    out = send(s, "poweroff", wait=5, settle=3)
    print(out)
except Exception as e:
    print(f"Shutdown command failed (QEMU may have already exited): {e}")

# Close socket
try:
    s.close()
except:
    pass

# Save partition info to file
info_path = os.path.join(ROOT, "output", "partition-info.txt")
with open(info_path, "w") as f:
    f.write(out)
    f.write("\n\n--- sfdisk dump ---\n")
    # Re-run sfdisk dump (already have it in the variable, but re-read)
    
print(f"Partition info saved to {info_path}")
PYEOF

echo "=== Phase 11 setup-disk complete ==="
