#!/bin/bash
# boot-test.sh - Boot the image in QEMU and capture logs

set -e

echo "=== Boot Testing HomeOS Image ==="
echo ""

# Create a test copy
echo "Step 1: Creating test copy..."
wsl -d Ubuntu -u root -- bash -c "
    cp ~/homeos-cfg.img ~/homeos-test.img
    ls -lh ~/homeos-test.img
"

# Run secret scan first
echo ""
echo "Step 2: Running secret scan..."
wsl -d Ubuntu -u root -- bash -c "
    cd /mnt/g/Obsidian_Vaults/Mugen/Projects/portable-home-os
    bash scripts/scan-known-values.sh ~/homeos-test.img
" || {
    echo "Secret scan failed!"
    exit 1
}

# Boot the image
echo ""
echo "Step 3: Booting image in QEMU..."
wsl -d Ubuntu -u root -- bash -c "
    timeout 60 qemu-system-x86_64 \
        -machine q35 -cpu qemu64 -m 2G \
        -drive if=pflash,format=raw,unit=0,file=/usr/share/OVMF/OVMF_CODE_4M.fd,readonly=on \
        -drive if=pflash,format=raw,unit=1,file=/tmp/OVMF_VARS_4M.fd \
        -drive file=~/homeos-test.img,format=raw,if=virtio \
        -nographic -no-reboot -serial mon:stdio \
        2>&1 | tee ~/boot-log.txt | head -200
" || {
    echo "Boot test completed (timeout or error)"
}

echo ""
echo "=== Boot Test Complete ==="
echo "Log saved to: ~/boot-log.txt (in WSL)"