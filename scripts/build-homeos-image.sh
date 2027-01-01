#!/bin/bash
# build-homeos-image.sh - Build full-featured HomeOS image
# Uses alpine-make-vm-image with UEFI boot mode

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
OUTPUT_DIR="$PROJECT_ROOT/output"
BUILD_DIR="$OUTPUT_DIR/build"

echo "=== Building Full-Featured HomeOS Image ==="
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

# Alpine version used by the project
ALPINE_BRANCH="v3.20"
echo "Using Alpine branch: $ALPINE_BRANCH"

# Build the image
echo ""
echo "Step 1: Building base image with alpine-make-vm-image..."
IMAGE_PATH="$BUILD_DIR/homeos-base.img"

wsl -d Ubuntu -u root -- bash -c "
    cd /tmp/alpine-make-vm-image && \
    rm -f /tmp/homeos-base.img && \
    ./alpine-make-vm-image \
        --image-format raw \
        --image-size 4G \
        --boot-mode UEFI \
        --kernel-flavor lts \
        --branch $ALPINE_BRANCH \
        /tmp/homeos-base.img \
        /tmp/homeos-build/setup-homeos.sh
" 2>&1 | tee "$BUILD_DIR/build.log"

if [ ! -f "$BUILD_DIR/homeos-base.img" ]; then
    echo "Error: Image build failed"
    exit 1
fi

echo "Base image created: $BUILD_DIR/homeos-base.img"

# Copy to output directory
echo ""
echo "Step 2: Copying image to output directory..."
cp "$BUILD_DIR/homeos-base.img" "$OUTPUT_DIR/homeos-full.img"

echo "Image copied to: $OUTPUT_DIR/homeos-full.img"

# Show image info
echo ""
echo "Step 3: Image information..."
wsl -d Ubuntu -u root -- bash -c "
    echo 'Disk image info:'
    qemu-img info '$OUTPUT_DIR/homeos-full.img'
    echo ''
    echo 'Partition table:'
    sfdisk -l '$OUTPUT_DIR/homeos-full.img'
"

echo ""
echo "=== Build Complete ==="
echo "Full-featured HomeOS image: $OUTPUT_DIR/homeos-full.img"
echo ""
echo "Next steps:"
echo "1. Add HOMEOS_CFG partition using sgdisk"
echo "2. Scan for sensitive values"
echo "3. Test boot in QEMU"