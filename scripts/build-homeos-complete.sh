#!/bin/bash
# build-homeos-complete.sh - Build complete HomeOS image with dashboard

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
OUTPUT_DIR="$PROJECT_ROOT/output"
BUILD_DIR="$OUTPUT_DIR/build"

echo "=== Building Complete HomeOS Image ==="
echo "Project root: $PROJECT_ROOT"
echo ""

# Create build directory
mkdir -p "$BUILD_DIR"

# Check prerequisites
echo "Checking prerequisites..."
if ! command -v wsl >/dev/null 2>&1; then
    echo "Error: WSL not found"
    exit 1
fi

# Copy setup script to WSL
echo "Copying setup script to WSL..."
wsl -d Ubuntu -u root -- bash -c "
    mkdir -p /tmp/homeos-build
    cp /mnt/g/Obsidian_Vaults/Mugen/Projects/portable-home-os/scripts/setup-homeos-complete.sh /tmp/homeos-build/
    chmod +x /tmp/homeos-build/setup-homeos-complete.sh
"

# Build the image with Alpine v3.25
echo ""
echo "Step 1: Building complete image with alpine-make-vm-image..."
IMAGE_PATH="$BUILD_DIR/homeos-complete.img"

wsl -d Ubuntu -u root -- bash -c "
    cd /tmp/alpine-make-vm-image && \
    rm -f /tmp/homeos-complete.img && \
    ./alpine-make-vm-image \
        --image-format raw \
        --image-size 8G \
        --boot-mode UEFI \
        --kernel-flavor lts \
        --branch v3.25 \
        --script-chroot \
        /tmp/homeos-complete.img \
        /tmp/homeos-build/setup-homeos-complete.sh
" 2>&1 | tee /tmp/build-complete.log

if [ ! -f "$BUILD_DIR/homeos-complete.img" ]; then
    echo "Error: Image build failed"
    exit 1
fi

echo "Complete image created: $BUILD_DIR/homeos-complete.img"

# Copy to output directory
echo ""
echo "Step 2: Copying image to output directory..."
cp "$BUILD_DIR/homeos-complete.img" "$OUTPUT_DIR/homeos-complete.img"

echo "Image copied to: $OUTPUT_DIR/homeos-complete.img"

# Show image info
echo ""
echo "Step 3: Image information..."
wsl -d Ubuntu -u root -- bash -c "
    echo 'Disk image info:'
    qemu-img info '$OUTPUT_DIR/homeos-complete.img'
    echo ''
    echo 'Partition table:'
    sfdisk -l '$OUTPUT_DIR/homeos-complete.img'
"

echo ""
echo "=== Build Complete ==="
echo "Complete HomeOS image: $OUTPUT_DIR/homeos-complete.img"
echo ""
echo "Next steps:"
echo "1. Add HOMEOS_CFG partition using sgdisk"
echo "2. Scan for sensitive values"
echo "3. Test boot in QEMU"