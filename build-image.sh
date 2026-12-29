#!/bin/sh
# build-image.sh — reproducible Portable Home OS image builder.
# Builds a QEMU/VM bootable system image from the Alpine donor + homeos overlay.
# Runs entirely from this repo; artifacts land in build/.
#
# Phases:
#   1) base: alpine sys-install image (via QEMU setup-disk, see scripts/phase3-boot.sh)
#   2) overlay: install packages + services + config (via scripts/push-overlay.sh)
#   3) verify: boot image, assert state machine reaches expected state (scripts/verify-image.sh)
#
# This wrapper documents the pipeline and calls the pieces that exist.
set -euo pipefail
cd "$(cd "$(dirname "$0")" && pwd -W)"
mkdir -p build

echo "Portable Home OS — build pipeline"
echo "  base image : output/alpine-ram.img (Phase 3, built via scripts/phase3-boot.sh)"
echo "  overlay    : services/ + config/ (push via scripts/push-overlay.sh)"
echo "  verify     : scripts/verify-image.sh"
echo

# Check for sensitive files before proceeding
echo "Checking for sensitive files..."
SENSITIVE_PATTERNS="tailscale\.key|rdp\.creds|truenas_key|homeos\.conf"
SENSITIVE_VALUES="<HOME_PC_MAC>|<HOME_PC_TAILNET_IP>|<TRUENAS_IP>|<OLD_TAILNET_IP>"

# Check if any sensitive files are in the overlay
if find services/ config/ -type f \( -name "*.key" -o -name "*.creds" \) 2>/dev/null | grep -q .; then
  echo "ERROR: Sensitive files found in overlay (services/ or config/):"
  find services/ config/ -type f \( -name "*.key" -o -name "*.creds" \) 2>/dev/null
  echo "Build aborted. Remove sensitive files and try again."
  exit 1
fi

# Check for placeholder values in config files
if find config/ -name "*.conf" -o -name "*.example" | xargs grep -l "$SENSITIVE_VALUES" 2>/dev/null | grep -q .; then
  echo "ERROR: Placeholder values found in config files:"
  find config/ -name "*.conf" -o -name "*.example" | xargs grep -l "$SENSITIVE_VALUES" 2>/dev/null
  echo "Build aborted. Replace placeholders with real values or remove the files."
  exit 1
fi

echo "No sensitive files or placeholder values found in overlay."
echo

echo "Run: bash scripts/phase3-boot.sh          # build base (needs QEMU + donor ISO)"
echo "     bash scripts/push-overlay.sh         # push services/config into base"
echo "     bash scripts/verify-image.sh         # boot + assert state machine"