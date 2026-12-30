#!/bin/bash
# test-clean-image.sh - Test clean image with and without HOMEOS_CFG settings
#
# This script:
# 1. Boots clean image without settings - should show "not configured"
# 2. Boots clean image with dummy settings - should use them
# 3. Verifies no sensitive data is present
#
# Usage: bash scripts/test-clean-image.sh

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
OUTPUT_DIR="$PROJECT_ROOT/output"
QEMU="C:/Program Files/qemu/qemu-system-x86_64.exe"

CLEAN_IMG="$OUTPUT_DIR/clean-test.img"
TIMEOUT=180  # 3 minutes

if [ ! -f "$CLEAN_IMG" ]; then
    echo "Error: Clean image not found: $CLEAN_IMG"
    echo "Run scripts/build-clean-image.sh first"
    exit 1
fi

echo "=== Testing Clean Image ==="
echo "Image: $CLEAN_IMG"
echo ""

# Test 1: Boot without settings
echo "Test 1: Boot without HOMEOS_CFG settings"
echo "Expected: System shows 'not configured' message"
echo ""

# Create a copy without config
TEST_IMG_NO_CFG="${CLEAN_IMG%.img}-no-cfg.img"
cp -f "$CLEAN_IMG" "$TEST_IMG_NO_CFG"

# Boot and capture output
timeout $TIMEOUT "$QEMU" \
    -machine q35 \
    -cpu qemu64 \
    -m 2G \
    -drive file="$TEST_IMG_NO_CFG",format=raw,index=0 \
    -nographic \
    -no-reboot \
    -serial mon:stdio \
    2>&1 | tee "$OUTPUT_DIR/test-no-cfg.log" || true

# Check for "not configured" message
if grep -q "HOME OS — NOT CONFIGURED" "$OUTPUT_DIR/test-no-cfg.log"; then
    echo "✓ PASS: System showed 'not configured' message"
else
    echo "✗ FAIL: System did not show 'not configured' message"
    echo "Check: $OUTPUT_DIR/test-no-cfg.log"
    exit 1
fi

echo ""

# Test 2: Boot with dummy settings
echo "Test 2: Boot with dummy HOMEOS_CFG settings"
echo "Expected: System uses the dummy settings"
echo ""

# Create a copy with dummy config
TEST_IMG_WITH_CFG="${CLEAN_IMG%.img}-with-cfg.img"
cp -f "$CLEAN_IMG" "$TEST_IMG_WITH_CFG"

# Create dummy config
DUMMY_CONFIG="$OUTPUT_DIR/dummy-homeos.conf"
cat > "$DUMMY_CONFIG" << 'EOF'
# Dummy test configuration
HOMEOS_CONFIG_VERSION=1
HOME_PC_ADDRESS=192.168.1.100
HOME_PC_TAILNET_IP=192.168.1.100
HOME_PC_MAC=00:11:22:33:44:55
HOME_PC_RDP_PORT=3389
MACHINE_NAME=test-homeos
HOME_PC_WOL=0
HOME_PC_WAKE_WAIT=30
RECONNECT_DELAY=1
RECONNECT_BACKOFF_MAX=10
NET_RETRY_MIN=1
NET_RETRY_MAX=10
HOMEOS_SKIP_VPN=1
EOF

# Note: In a real test, we would:
# 1. Mount the HOMEOS_CFG partition
# 2. Copy the dummy config to it
# 3. Boot the image
# For now, we'll just document this step

echo "  Dummy config created: $DUMMY_CONFIG"
echo "  (Manual step: Copy this to HOMEOS_CFG partition and boot)"
echo ""

# Test 3: Scan for sensitive data
echo "Test 3: Scanning for sensitive data"
echo ""

if [ -f "$PROJECT_ROOT/config/known-values.txt" ]; then
    sh "$SCRIPT_DIR/scan-known-values.sh" "$CLEAN_IMG" || {
        echo "✗ FAIL: Sensitive data found in clean image"
        exit 1
    }
else
    echo "  Warning: known-values.txt not found, skipping scan"
fi

echo ""
echo "=== Test Complete ==="
echo ""
echo "Logs:"
echo "  Test 1 (no config): $OUTPUT_DIR/test-no-cfg.log"
echo ""
echo "Next steps:"
echo "  1. Manually test with dummy settings"
echo "  2. Verify system uses the settings"
echo "  3. Verify no crashes or hangs"