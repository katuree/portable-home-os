#!/bin/bash
# build-final-image.sh - Build complete HomeOS image with all requirements

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"

echo "=== Building Final HomeOS Image ==="
echo "Project root: $PROJECT_ROOT"
echo ""

# Step 1: Copy necessary files to WSL
echo "Step 1: Copying files to WSL..."
wsl -d Ubuntu -u root -- bash -c "
    mkdir -p /tmp/homeos-build
    cp /mnt/g/Obsidian_Vaults/Mugen/Projects/portable-home-os/scripts/setup-homeos-final.sh /tmp/homeos-build/
    cp -r /mnt/g/Obsidian_Vaults/Mugen/Projects/portable-home-os/services /tmp/homeos-build/
    cp -r /mnt/g/Obsidian_Vaults/Mugen/Projects/portable-home-os/ui /tmp/homeos-build/
    cp -r /mnt/g/Obsidian_Vaults/Mugen/Projects/portable-home-os/config /tmp/homeos-build/
    chmod +x /tmp/homeos-build/setup-homeos-final.sh
"

# Step 2: Build the image
echo ""
echo "Step 2: Building image with alpine-make-vm-image..."
wsl -d Ubuntu -u root -- bash -c "
    cd /tmp && \
    rm -f /tmp/homeos-final.img && \
    ./alpine-make-vm-image \
        --image-format raw \
        --image-size 8G \
        --boot-mode UEFI \
        --kernel-flavor lts \
        --branch v3.25 \
        --script-chroot \
        /tmp/homeos-final.img \
        /tmp/homeos-build/setup-homeos-final.sh
" 2>&1 | tee /tmp/build-final.log

if [ ! -f /tmp/homeos-final.img ]; then
    echo "Error: Image build failed"
    exit 1
fi

echo ""
echo "=== Build Complete ==="
echo "Image: /tmp/homeos-final.img (in WSL)"
echo ""
echo "Next steps:"
echo "1. Add HOMEOS_CFG partition"
echo "2. Run secret scan"
echo "3. Test boot"