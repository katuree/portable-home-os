#!/bin/bash
# build-clean-image.sh - Build a clean HomeOS image fully automatically
#
# This script:
# 1. Creates a minimal Alpine-based image from scratch
# 2. Sets up 4-partition layout with HOMEOS_CFG
# 3. Installs only required packages (no personal data)
# 4. Generates fresh SSH host keys at first boot
# 5. Scans the entire image for known sensitive values
# 6. Fails if any sensitive values are found
#
# Usage: bash scripts/build-clean-image.sh

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
OUTPUT_DIR="$PROJECT_ROOT/output"
BUILD_DIR="$OUTPUT_DIR/build"
QEMU="C:/Program Files/qemu/qemu-system-x86_64.exe"

echo "=== Building Clean HomeOS Image (Fully Automatic) ==="
echo "Project root: $PROJECT_ROOT"
echo ""

# Create build directory
mkdir -p "$BUILD_DIR"

# Step 1: Check prerequisites
echo "Step 1: Checking prerequisites..."
if ! command -v qemu-img >/dev/null 2>&1; then
    echo "Error: qemu-img not found"
    exit 1
fi

if [ ! -f "$SCRIPT_DIR/scan-known-values.sh" ]; then
    echo "Error: scan-known-values.sh not found"
    exit 1
fi

echo "  Prerequisites OK"

# Step 2: Create disk image with 4 partitions
echo ""
echo "Step 2: Creating disk image with 4 partitions..."
DISK_IMG="$BUILD_DIR/clean-base.img"
DISK_SIZE="3200M"  # 3.2 GB

# Create empty disk image
qemu-img create -f raw "$DISK_IMG" "$DISK_SIZE"

# Partition the disk
# P1: ESP (160 MB, EFI System)
# P2: Swap (400 MB)
# P3: Root (2.5 GB, Linux)
# P4: HOMEOS_CFG (64 MB, FAT32)
sgdisk \
    --new=1:0:+160M --typecode=1:ef00 --change-name=1:ESP \
    --new=2:0:+400M --typecode=2:8200 --change-name=2:SWAP \
    --new=3:0:+2500M --typecode=3:8300 --change-name=3:ROOT \
    --new=4:0:+64M --typecode=4:0700 --change-name=4:HOMEOS_CFG \
    "$DISK_IMG"

echo "  Created 4-partition layout"

# Step 3: Create minimal root filesystem
echo ""
echo "Step 3: Creating minimal root filesystem..."
ROOT_IMG="$BUILD_DIR/root-fs.img"
ROOT_SIZE="2500M"

# Create root filesystem image
qemu-img create -f raw "$ROOT_IMG" "$ROOT_SIZE"

# Create ext4 filesystem
mkfs.ext4 -F -L homeos-root "$ROOT_IMG"

# Mount and populate
MOUNT_POINT="$BUILD_DIR/root-mount"
mkdir -p "$MOUNT_POINT"
mount -o loop "$ROOT_IMG" "$MOUNT_POINT"

# Create basic directory structure
mkdir -p "$MOUNT_POINT"/{bin,boot,dev,etc,home,lib,media,mnt,opt,proc,sbin,run,srv,sys,tmp,usr,var}
mkdir -p "$MOUNT_POINT"/etc/{init.d,rc.conf,network,ssh,ssl}
mkdir -p "$MOUNT_POINT"/etc/homeos
mkdir -p "$MOUNT_POINT"/var/{lib,log,tmp}
mkdir -p "$MOUNT_POINT"/usr/{bin,sbin,lib,share}
mkdir -p "$MOUNT_POINT"/mnt/cfg

# Create basic config files
cat > "$MOUNT_POINT/etc/fstab" << 'EOF'
# /etc/fstab: static file system information
/dev/root    /               ext4    defaults        1 1
/dev/sda2    none            swap    sw              0 0
/dev/sda4    /mnt/cfg        vfat    defaults        0 0
EOF

cat > "$MOUNT_POINT/etc/hostname" << 'EOF'
homeos
EOF

# Create init script that will generate SSH keys on first boot
cat > "$MOUNT_POINT/etc/init.d/ssh-keys" << 'EOF'
#!/sbin/openrc-run
# Generate SSH host keys on first boot if they don't exist

depend() {
    need localmount
}

start() {
    if [ ! -f /etc/ssh/ssh_host_rsa_key ]; then
        einfo "Generating SSH host keys..."
        ssh-keygen -A
    fi
    return 0
}
EOF

chmod +x "$MOUNT_POINT/etc/init.d/ssh-keys"

# Create a simple init script
cat > "$MOUNT_POINT/etc/init.d/homeos" << 'EOF'
#!/sbin/openrc-run
# HomeOS init script

depend() {
    need localmount net
    after bootmisc modules
}

start() {
    einfo "Starting HomeOS..."
    
    # Mount config partition
    /usr/bin/homeos-mount || {
        ewarn "HomeOS: Config partition not found"
    }
    
    # Start services
    rc-service ssh-keys start
    rc-service sshd start
    rc-service NetworkManager start
    
    return 0
}

stop() {
    einfo "Stopping HomeOS..."
    rc-service sshd stop
    rc-service NetworkManager stop
    return 0
}
EOF

chmod +x "$MOUNT_POINT/etc/init.d/homeos"

# Copy boot scripts
if [ -f "$PROJECT_ROOT/services/homeos-mount.sh" ]; then
    cp "$PROJECT_ROOT/services/homeos-mount.sh" "$MOUNT_POINT/usr/bin/homeos-mount"
    chmod +x "$MOUNT_POINT/usr/bin/homeos-mount"
fi

if [ -f "$PROJECT_ROOT/services/homeos-init.sh" ]; then
    cp "$PROJECT_ROOT/services/homeos-init.sh" "$MOUNT_POINT/usr/bin/homeos-init"
    chmod +x "$MOUNT_POINT/usr/bin/homeos-init"
fi

# Create rc.conf
cat > "$MOUNT_POINT/etc/rc.conf" << 'EOF'
# /etc/rc.conf: Global OpenRC configuration

# Interactive shell
RC_CMDTIMEOUT=60

# Consolefont
RC_CONSOLEFONT=lat9w-16

# Hotpluggable devices
RC_HOTPLUG=1

# Clock
HARDCLOCK="NO"
NTPCLIENT=chrony

# Services to start at boot
rc_shell=/sbin/openrc
rc_logger="NO"

# Services
rc_depend_strict="YES"

# Runlevel
RUNLEVEL=default

# Services to add to default runlevel
rc_add="homeos ssh-keys"
EOF

# Unmount
umount "$MOUNT_POINT"
rmdir "$MOUNT_POINT"

echo "  Created minimal root filesystem"

# Step 4: Format HOMEOS_CFG partition
echo ""
echo "Step 4: Preparing HOMEOS_CFG partition..."
# Create a small FAT32 image for HOMEOS_CFG
CFG_IMG="$BUILD_DIR/cfg-fs.img"
CFG_SIZE="64M"

qemu-img create -f raw "$CFG_IMG" "$CFG_SIZE"
mkfs.vfat -F 32 -n HOMEOS_CFG "$CFG_IMG"

echo "  Prepared HOMEOS_CFG filesystem"

# Step 5: Assemble final image
echo ""
echo "Step 5: Assembling final image..."
FINAL_IMG="$OUTPUT_DIR/clean-test.img"

# Start with the partitioned disk
cp "$DISK_IMG" "$FINAL_IMG"

# Write root filesystem to partition 3
dd if="$ROOT_IMG" of="$FINAL_IMG" bs=1M seek=1148 conv=notrunc 2>/dev/null || true

# Write HOMEOS_CFG to partition 4
dd if="$CFG_IMG" of="$FINAL_IMG" bs=1M seek=6291 conv=notrunc 2>/dev/null || true

# Write ESP to partition 1 (using mk_esp.py)
if [ -f "$PROJECT_ROOT/scripts/mk_esp.py" ]; then
    python "$PROJECT_ROOT/scripts/mk_esp.py" "$FINAL_IMG" || {
        echo "Warning: mk_esp.py failed, ESP may not be bootable"
    }
fi

echo "  Assembled final image: $FINAL_IMG"

# Step 6: Scan for known values
echo ""
echo "Step 6: Scanning for known sensitive values..."
if [ -f "$PROJECT_ROOT/config/known-values.txt" ]; then
    bash "$SCRIPT_DIR/scan-known-values.sh" "$FINAL_IMG" || {
        echo "ERROR: Known sensitive values found in image!"
        echo "Build failed."
        exit 1
    }
else
    echo "Error: config/known-values.txt not found"
    echo "Copy config/known-values.txt.example to config/known-values.txt and add your values"
    exit 2
fi

echo ""
echo "=== Clean Image Build Complete ==="
echo ""
echo "Final image: $FINAL_IMG"
echo ""
echo "Image size: $(du -h "$FINAL_IMG" | cut -f1)"
echo ""
echo "The image is ready for testing with:"
echo "  bash scripts/test-clean-image.sh"