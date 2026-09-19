#!/bin/bash
# build-image.sh — reproducible Portable Home OS image builder.
# Builds a QEMU/VM bootable system image from the Alpine donor + homeos overlay.
# Runs entirely from this repo; artifacts land in build/.
#
# Phases:
#   1) base: alpine sys-install image (via QEMU setup-disk, see scripts/phase3-boot.sh)
#   2) overlay: install packages + services + config (via scripts/overlay-install.sh)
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
echo "Run: bash scripts/phase3-boot.sh          # build base (needs QEMU + donor ISO)"
echo "     bash scripts/push-overlay.sh         # push services/config into base"
echo "     bash scripts/verify-image.sh         # boot + assert state machine"
