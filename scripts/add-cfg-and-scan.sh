#!/bin/bash
# add-cfg-and-scan.sh - Add HOMEOS_CFG partition and run secret scan

set -e

echo "=== Adding HOMEOS_CFG Partition and Running Secret Scan ==="
echo ""

# Step 1: Create working copy
echo "Step 1: Creating working copy..."
wsl -d Ubuntu -u root -- bash -c "
    cp /tmp/homeos-final.img ~/homeos-work.img
    ls -lh ~/homeos-work.img
"

# Step 2: Add HOMEOS_CFG partition using sgdisk
echo ""
echo "Step 2: Adding HOMEOS_CFG partition..."
wsl -d Ubuntu -u root -- bash -c "
    # Attach the image as NBD device
    modprobe nbd max_part=16
    qemu-nbd --connect=/dev/nbd0 ~/homeos-work.img
    sleep 2
    
    # Check current partition table
    echo 'Current partition table:'
    sfdisk -l /dev/nbd0
    
    # Add HOMEOS_CFG partition (64 MB at the end)
    # Get the last sector
    LAST_SECTOR=\$(sfdisk -l /dev/nbd0 | grep 'Disk.*sectors' | awk '{print \$5}')
    
    # Create new partition starting after the last one
    # We'll add it as partition 3
    echo -e ',,\n' | sfdisk --no-reread -N 3 /dev/nbd0
    
    # Set the partition type to FAT32 (LBA)
    sgdisk --typecode=3:0700 --change-name=3:HOMEOS_CFG /dev/nbd0
    
    # Format the new partition as FAT32
    mkfs.vfat -F32 -n HOMEOS_CFG /dev/nbd0p3
    
    # Verify
    echo ''
    echo 'New partition table:'
    sfdisk -l /dev/nbd0
    
    # Disconnect NBD
    qemu-nbd --disconnect=/dev/nbd0
"

# Step 3: Run secret scan
echo ""
echo "Step 3: Running secret scan..."
wsl -d Ubuntu -u root -- bash -c "
    cd /mnt/g/Obsidian_Vaults/Mugen/Projects/portable-home-os
    bash scripts/scan-known-values.sh ~/homeos-work.img
"

echo ""
echo "=== Complete ==="
echo "Image with HOMEOS_CFG: ~/homeos-work.img (in WSL)"
echo "Secret scan completed."