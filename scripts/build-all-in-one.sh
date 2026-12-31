#!/bin/bash
# build-all-in-one.sh - Complete HomeOS image build with all requirements in one run

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
OUTPUT_IMG="/home/ganesh/homeos-final.img"

echo "=== Building Complete HomeOS Image (All-in-One) ==="
echo "Project root: $PROJECT_ROOT"
echo "Output image: $OUTPUT_IMG"
echo ""

# Step 1: Download alpine-make-vm-image
echo "Step 1: Downloading alpine-make-vm-image..."
wsl -d Ubuntu -u root -- bash -c "
    cd /tmp
    rm -f alpine-make-vm-image
    wget -q https://raw.githubusercontent.com/alpinelinux/alpine-make-vm-image/v0.13.4/alpine-make-vm-image
    chmod +x alpine-make-vm-image
    ls -lh alpine-make-vm-image
"

# Step 2: Copy necessary files to WSL
echo ""
echo "Step 2: Copying project files to WSL..."
wsl -d Ubuntu -u root -- bash -c "
    mkdir -p /tmp/homeos-build
    cp /mnt/g/Obsidian_Vaults/Mugen/Projects/portable-home-os/scripts/setup-homeos-final.sh /tmp/homeos-build/
    cp -r /mnt/g/Obsidian_Vaults/Mugen/Projects/portable-home-os/services /tmp/homeos-build/
    cp -r /mnt/g/Obsidian_Vaults/Mugen/Projects/portable-home-os/ui /tmp/homeos-build/
    cp -r /mnt/g/Obsidian_Vaults/Mugen/Projects/portable-home-os/config /tmp/homeos-build/
    chmod +x /tmp/homeos-build/setup-homeos-final.sh
"

# Step 3: Build the image
echo ""
echo "Step 3: Building image with alpine-make-vm-image..."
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
" 2>&1 | tee /tmp/build-all-in-one.log

if [ ! -f /tmp/homeos-final.img ]; then
    echo "Error: Image build failed"
    exit 1
fi

# Step 4: Add HOMEOS_CFG partition
echo ""
echo "Step 4: Adding HOMEOS_CFG partition..."
wsl -d Ubuntu -u root -- bash -c "
    # Extend the image by 128MB to make room for HOMEOS_CFG
    truncate -s +128M /tmp/homeos-final.img
    
    # Move backup GPT to end of disk
    sgdisk -e /tmp/homeos-final.img
    
    # Create partition 3 (HOMEOS_CFG)
    sgdisk -n 3:0:+64M -t 3:0700 -c 3:HOMEOS_CFG /tmp/homeos-final.img
    
    # Get the start sector of partition 3
    start=\$(sgdisk -i 3 /tmp/homeos-final.img | grep 'First sector:' | awk '{print \$3}')
    echo \"Partition 3 starts at sector: \$start\"
    
    # Format as FAT32
    mkfs.vfat -F 32 -s 1 -n HOMEOS_CFG --offset=\$start /tmp/homeos-final.img 65536
    
    echo ''
    echo '=== Partition Table ==='
    sgdisk -p /tmp/homeos-final.img
"

# Step 5: Copy to final location and set ownership
echo ""
echo "Step 5: Copying to final location..."
wsl -d Ubuntu -u root -- bash -c "
    cp /tmp/homeos-final.img $OUTPUT_IMG
    chown ganesh:ganesh $OUTPUT_IMG
    ls -lh $OUTPUT_IMG
"

# Step 6: Run secret scan
echo ""
echo "Step 6: Running secret scan..."
wsl -d Ubuntu -u root -- bash -c "
    cd /mnt/g/Obsidian_Vaults/Mugen/Projects/portable-home-os
    bash scripts/scan-known-values.sh $OUTPUT_IMG
" || {
    echo "Secret scan failed!"
    exit 1
}

echo ""
echo "=== Build Complete ==="
echo "Image: $OUTPUT_IMG"
echo ""
echo "Verification commands:"
echo "  ls -lh $OUTPUT_IMG"
echo "  sgdisk -p $OUTPUT_IMG"
echo "  mdir -i $OUTPUT_IMG@@1M ::/EFI/BOOT"
echo "  mdir -i $OUTPUT_IMG@@1M ::/grub"