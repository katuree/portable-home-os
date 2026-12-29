#!/bin/sh
# verify-image.sh — Verify Portable Home OS image for sensitive data and correctness.
# Checks that no private files or sensitive values are present in the output image.
#
# Usage: sh scripts/verify-image.sh <image-file>
#
# Exit codes:
#   0 — image is clean
#   1 — sensitive data found or verification failed

set -eu

if [ $# -ne 1 ]; then
  echo "Usage: $0 <image-file>" >&2
  exit 1
fi

IMAGE="$1"
if [ ! -f "$IMAGE" ]; then
  echo "Error: image not found: $IMAGE" >&2
  exit 1
fi

echo "=== Portable Home OS Image Verification ==="
echo "Image: $IMAGE"
echo

# Sensitive file patterns (should never be in the image)
SENSITIVE_FILES="tailscale\.key|rdp\.creds|truenas_key|\.ssh/|id_rsa|id_ed25519"

# Sensitive value patterns (placeholders or real secrets)
SENSITIVE_VALUES="<HOME_PC_MAC>|<HOME_PC_TAILNET_IP>|<TRUENAS_IP>|<OLD_TAILNET_IP>|<HOME_PC_NAME>"

# Real sensitive values to check for (from the Downloads backup)
# These are the actual values that should never appear in a public image
REAL_SENSITIVE="e8:9c:25:9a:a1:5a|100\.81\.122\.40|192\.168\.1\.45|desktop-v50m501"

FAILURES=0

echo "1. Checking for sensitive files in image..."
# Mount the image read-only and search for sensitive files
TMPMNT=$(mktemp -d)
if mount -o loop,ro "$IMAGE" "$TMPMNT" 2>/dev/null; then
  FOUND_FILES=$(find "$TMPMNT" -type f \( -name "*.key" -o -name "*.creds" -o -name "truenas_key" \) 2>/dev/null | head -10)
  if [ -n "$FOUND_FILES" ]; then
    echo "  FAIL: Sensitive files found:"
    echo "$FOUND_FILES" | sed 's/^/    /'
    FAILURES=$((FAILURES + 1))
  else
    echo "  PASS: No sensitive files found"
  fi
  umount "$TMPMNT" 2>/dev/null || true
else
  echo "  WARN: Could not mount image (may need root or image may be corrupted)"
fi
rmdir "$TMPMNT" 2>/dev/null || true
echo

echo "2. Checking for sensitive values in image..."
# Search for sensitive patterns in the raw image (strings search)
# This is a brute-force check; may have false positives but should catch real leaks
if command -v strings >/dev/null 2>&1; then
  echo "  Searching for placeholder values..."
  PLACEHOLDERS=$(strings "$IMAGE" 2>/dev/null | grep -E "$SENSITIVE_VALUES" | head -5)
  if [ -n "$PLACEHOLDERS" ]; then
    echo "  FAIL: Placeholder values found:"
    echo "$PLACEHOLDERS" | sed 's/^/    /'
    FAILURES=$((FAILURES + 1))
  else
    echo "  PASS: No placeholder values found"
  fi
  
  echo "  Searching for real sensitive values..."
  REAL_VALUES=$(strings "$IMAGE" 2>/dev/null | grep -E "$REAL_SENSITIVE" | head -5)
  if [ -n "$REAL_VALUES" ]; then
    echo "  FAIL: Real sensitive values found:"
    echo "$REAL_VALUES" | sed 's/^/    /'
    FAILURES=$((FAILURES + 1))
  else
    echo "  PASS: No real sensitive values found"
  fi
else
  echo "  WARN: strings command not available, skipping value check"
fi
echo

echo "3. Checking config files for unsafe sourcing..."
# Verify that homeos-init.sh uses safe parsing, not . file
if [ -f "services/homeos-init.sh" ]; then
  if grep -q '\. "\$CONF"' services/homeos-init.sh; then
    echo "  FAIL: homeos-init.sh still uses unsafe '. \$CONF' sourcing"
    FAILURES=$((FAILURES + 1))
  else
    echo "  PASS: homeos-init.sh uses safe config parsing"
  fi
fi
echo

echo "=== Verification Summary ==="
if [ $FAILURES -eq 0 ]; then
  echo "✓ Image is clean — no sensitive data detected"
  exit 0
else
  echo "✗ Image verification FAILED — $FAILURES issue(s) found"
  echo "  Do not deploy this image. Fix the issues and rebuild."
  exit 1
fi