#!/bin/bash
# build-all-in-one.sh - Complete HomeOS image build with all requirements in one run

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
OUTPUT_IMG="/home/ganesh/homeos-final.img"
BUILD_DIR="/root/homeos-build"

echo "=== Building Complete HomeOS Image (All-in-One) ==="
echo "Project root: $PROJECT_ROOT"
echo "Output image: $OUTPUT_IMG"
echo "Build directory: $BUILD_DIR"
echo ""

# Step 1: Create build directory and download alpine-make-vm-image
echo "Step 1: Creating build directory and downloading alpine-make-vm-image..."
wsl -d Ubuntu -u root -- bash -c "
    mkdir -p $BUILD_DIR
    cd $BUILD_DIR
    rm -f alpine-make-vm-image
    wget -q https://raw.githubusercontent.com/alpinelinux/alpine-make-vm-image/v0.13.4/alpine-make-vm-image
    chmod +x alpine-make-vm-image
    ls -lh alpine-make-vm-image
"

# Step 2: Copy necessary files to WSL
echo ""
echo "Step 2: Copying project files to WSL..."
wsl -d Ubuntu -u root -- bash -c "
    cp /mnt/g/Obsidian_Vaults/Mugen/Projects/portable-home-os/scripts/setup-homeos-final.sh $BUILD_DIR/
    cp -r /mnt/g/Obsidian_Vaults/Mugen/Projects/portable-home-os/services $BUILD_DIR/
    cp -r /mnt/g/Obsidian_Vaults/Mugen/Projects/portable-home-os/ui $BUILD_DIR/
    cp -r /mnt/g/Obsidian_Vaults/Mugen/Projects/portable-home-os/config $BUILD_DIR/
    chmod +x $BUILD_DIR/setup-homeos-final.sh
"

# Step 3: Build the image
echo ""
echo "Step 3: Building image with alpine-make-vm-image..."
wsl -d Ubuntu -u root -- bash -c "
    cd $BUILD_DIR && \
    rm -f $BUILD_DIR/homeos-final.img && \
    ./alpine-make-vm-image \
        --image-format raw \
        --image-size 8G \
        --boot-mode UEFI \
        --kernel-flavor lts \
        --branch v3.25 \
        --script-chroot \
        $BUILD_DIR/homeos-final.img \
        $BUILD_DIR/setup-homeos-final.sh
" 2>&1 | tee $BUILD_DIR/build-all-in-one.log

if [ ! -f $BUILD_DIR/homeos-final.img ]; then
    echo "Error: Image build failed"
    exit 1
fi

# Step 4: Add HOMEOS_CFG partition
echo ""
echo "Step 4: Adding HOMEOS_CFG partition..."
wsl -d Ubuntu -u root -- bash -c "
    # Extend the image by 128MB to make room for HOMEOS_CFG
    truncate -s +128M $BUILD_DIR/homeos-final.img
    
    # Move backup GPT to end of disk
    sgdisk -e $BUILD_DIR/homeos-final.img
    
    # Create partition 3 (HOMEOS_CFG)
    sgdisk -n 3:0:+64M -t 3:0700 -c 3:HOMEOS_CFG $BUILD_DIR/homeos-final.img
    
    # Get the start sector of partition 3 using awk
    START_SECTOR=\$(sgdisk -i 3 $BUILD_DIR/homeos-final.img | awk '/First sector:/ {print \$3}')
    echo \"Partition 3 starts at sector: \$START_SECTOR\"
    
    if [ -z \"\$START_SECTOR\" ]; then
        echo 'ERROR: Could not determine partition 3 start sector'
        exit 1
    fi
    
    # Format as FAT32 using the sector number directly
    mkfs.vfat -F 32 -s 1 -n HOMEOS_CFG --offset=\$START_SECTOR $BUILD_DIR/homeos-final.img 65536
    
    echo ''
    echo '=== Partition Table ==='
    sgdisk -p $BUILD_DIR/homeos-final.img
"

# Step 5: Copy to final location and set ownership
echo ""
echo "Step 5: Copying to final location..."
wsl -d Ubuntu -u root -- bash -c "
    cp $BUILD_DIR/homeos-final.img $OUTPUT_IMG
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

# Step 7: Boot test in QEMU
echo ""
echo "Step 7: Boot testing in QEMU..."
wsl -d Ubuntu -u root -- bash -c "
    # Create a test copy
    cp $OUTPUT_IMG /tmp/homeos-test.img
    
    # Boot in QEMU with serial console
    timeout 120 qemu-system-x86_64 \
        -machine q35 -cpu qemu64 -m 2G \
        -drive if=pflash,format=raw,unit=0,file=/usr/share/OVMF/OVMF_CODE_4M.fd,readonly=on \
        -drive if=pflash,format=raw,unit=1,file=/tmp/OVMF_VARS_4M.fd \
        -drive file=/tmp/homeos-test.img,format=raw,if=virtio \
        -nographic -no-reboot -serial mon:stdio \
        2>&1 | tee /tmp/boot-test.log | head -200
    
    echo ''
    echo '=== Boot test completed ==='
    echo 'Log saved to: /tmp/boot-test.log'
" || {
    echo "Boot test failed or timed out"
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