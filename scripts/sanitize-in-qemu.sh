#!/bin/bash
# sanitize-in-qemu.sh - Boot cfg-test.img in QEMU and remove sensitive files
#
# This script:
# 1. Boots the image in QEMU with a serial console
# 2. Removes all sensitive files identified in the audit
# 3. Verifies they're gone
# 4. Shuts down cleanly
#
# Usage: bash scripts/sanitize-in-qemu.sh

set -e

IMG_PATH="${1:-output/cfg-test.img}"
QEMU="C:/Program Files/qemu/qemu-system-x86_64.exe"
TIMEOUT=300  # 5 minutes

if [ ! -f "$IMG_PATH" ]; then
    echo "Error: Image not found: $IMG_PATH"
    exit 1
fi

echo "=== Sanitizing Image in QEMU ==="
echo "Image: $IMG_PATH"
echo ""

# Create a sanitized copy
SANITIZED="${IMG_PATH%.img}-sanitized.img"
cp -f "$IMG_PATH" "$SANITIZED"

# Create sanitization script to run inside the VM
cat > /tmp/sanitize-vm.sh << 'SANITIZE_EOF'
#!/bin/sh
set -e

echo "=== Starting sanitization ==="

# Remove sensitive files
echo "Removing sensitive files..."
rm -f /etc/homeos/tailscale.key
rm -f /etc/homeos/rdp.creds
rm -f /etc/homeos/truenas_key
rm -f /var/lib/tailscale/tailscaled.state
rm -f /root/.ssh/authorized_keys
rm -f /root/.ssh/id_rsa
rm -f /root/.ssh/id_ed25519
rm -f /root/.ssh/id_ecdsa
rm -f /etc/wpa_supplicant/wpa_supplicant.conf
rm -f /tmp/homeos.conf.b64
rm -f /tmp/homeos.conf
rm -f /etc/resolv.pre-tailscale-backup.conf

# Clean sensitive directories
echo "Cleaning sensitive directories..."
rm -rf /var/lib/tailscale/*
rm -rf /etc/NetworkManager/system-connections/*

# Sanitize homeos.conf (keep structure, remove values)
echo "Sanitizing /etc/homeos/homeos.conf..."
if [ -f /etc/homeos/homeos.conf ]; then
    cp /etc/homeos/homeos.conf /etc/homeos/homeos.conf.backup
    # Keep comments and keys, remove values
    grep -v '^#' /etc/homeos/homeos.conf.backup | \
    grep -v '^$' | \
    sed 's/=.*/=/' > /etc/homeos/homeos.conf
    rm /etc/homeos/homeos.conf.backup
fi

# Verify sanitization
echo "Verifying sanitization..."
FAILED=0

for f in /etc/homeos/tailscale.key /etc/homeos/rdp.creds /etc/homeos/truenas_key; do
    if [ -f "$f" ]; then
        echo "FAIL: $f still exists"
        FAILED=1
    fi
done

for d in /var/lib/tailscale /etc/NetworkManager/system-connections; do
    if [ -d "$d" ] && [ "$(ls -A $d 2>/dev/null)" ]; then
        echo "FAIL: $d not empty"
        FAILED=1
    fi
done

if [ $FAILED -eq 0 ]; then
    echo "SUCCESS: All sensitive files removed"
else
    echo "ERROR: Sanitization incomplete"
    exit 1
fi

echo "=== Sanitization complete ==="
sync
poweroff -f
SANITIZE_EOF

chmod +x /tmp/sanitize-vm.sh

# Convert sanitization script to base64 for injection
SANITIZE_B64=$(base64 -w0 /tmp/sanitize-vm.sh)

# Create init script that runs sanitization
cat > /tmp/sanitize-init.sh << INIT_EOF
#!/bin/sh
# Mount root and run sanitization
mount -t proc proc /proc
mount -t sysfs sysfs /sys
mount -t devtmpfs devtmpfs /dev

# Run sanitization
echo "$SANITIZE_B64" | base64 -d > /tmp/sanitize.sh
chmod +x /tmp/sanitize.sh
/tmp/sanitize.sh
INIT_EOF

chmod +x /tmp/sanitize-init.sh

# Boot QEMU with sanitization script
echo "Booting QEMU with sanitization script..."
timeout $TIMEOUT "$QEMU" \
    -machine q35 \
    -cpu qemu64 \
    -m 2G \
    -drive file="$SANITIZED",format=raw,index=0 \
    -cdrom /dev/null \
    -nographic \
    -no-reboot \
    -serial mon:stdio \
    -append "init=/tmp/sanitize-init.sh console=ttyS0" \
    2>&1 | tee output/sanitize-boot.log || true

echo ""
echo "=== Checking results ==="

# Check if sanitization succeeded
if grep -q "SUCCESS: All sensitive files removed" output/sanitize-boot.log; then
    echo "✓ Sanitization successful"
    echo "Sanitized image: $SANITIZED"
else
    echo "✗ Sanitization may have failed - check output/sanitize-boot.log"
    exit 1
fi

# Clean up
rm -f /tmp/sanitize-vm.sh /tmp/sanitize-init.sh

echo ""
echo "Done."