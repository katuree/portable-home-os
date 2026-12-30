#!/bin/bash
# scan-known-values.sh - Scan raw image for known sensitive values
#
# This script reads known values from config/known-values.txt (local, not committed)
# and scans the entire raw image (including free space) for those values.
# If any are found, the build fails.
#
# Usage: sh scripts/scan-known-values.sh <image-file>

set -e

if [ $# -lt 1 ]; then
    echo "Usage: $0 <image-file>"
    exit 1
fi

IMG="$1"
VALUES_FILE="$(dirname "$0")/../config/known-values.txt"

if [ ! -f "$IMG" ]; then
    echo "Error: Image not found: $IMG"
    exit 1
fi

if [ ! -f "$VALUES_FILE" ]; then
    echo "Error: Known values file not found: $VALUES_FILE"
    echo "Copy known-values.txt.example to known-values.txt and add your values."
    exit 2
fi

# Check if file has any non-comment, non-empty lines
VALUE_COUNT=$(grep -v '^#' "$VALUES_FILE" | grep -v '^$' | wc -l | tr -d ' ')
if [ "$VALUE_COUNT" -eq 0 ]; then
    echo "Error: Known values file is empty (no values to scan for)"
    echo "Add at least one value to config/known-values.txt"
    exit 2
fi

echo "=== Scanning Image for Known Values ==="
echo "Image: $IMG"
echo "Values file: $VALUES_FILE"
echo ""
echo "Scanning for $VALUE_COUNT known values..."
echo ""

# Scan the entire image
FOUND=0
LINE_NUM=0

while IFS= read -r VALUE || [ -n "$VALUE" ]; do
    LINE_NUM=$((LINE_NUM + 1))
    
    # Skip empty lines and comments
    case "$VALUE" in
        ''|\#*) continue ;;
    esac
    
    # Search for this value in the image
    # Use grep with binary file handling
    if grep -a -F "$VALUE" "$IMG" >/dev/null 2>&1; then
        echo "FAIL: Found known value (line $LINE_NUM)"
        FOUND=$((FOUND + 1))
    else
        echo "OK: Value not found (line $LINE_NUM)"
    fi
    
done < "$VALUES_FILE"

echo ""
if [ $FOUND -gt 0 ]; then
    echo "=== SCAN FAILED ==="
    echo "Found $FOUND known value(s) in image."
    echo "This image contains sensitive data and cannot be used."
    exit 1
else
    echo "=== SCAN PASSED ==="
    echo "No known values found in image."
    exit 0
fi