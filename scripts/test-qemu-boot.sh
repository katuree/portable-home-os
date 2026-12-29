#!/bin/sh
# test-qemu-boot.sh — Verify Portable Home OS image boots in QEMU (BIOS and UEFI)
# Tests both BIOS (SYSLINUX) and UEFI (GRUB) boot paths.
# Requires: QEMU, output/alpine-ram.img, boot/efivars/edk2-i386-vars.fd
#
# Usage: sh scripts/test-qemu-boot.sh
#
# This script:
# 1. Boots the image in q35+BIOS mode
# 2. Boots the image in q35+UEFI mode (with fresh OVMF vars)
# 3. Verifies both reach login prompt and state machine starts
# 4. Documents results in output/task4-qemu-test-results.txt

set -eu

REPO_DIR="$(cd "$(dirname "$0")/.." && pwd -W)"
cd "$REPO_DIR"

QEMU="C:/Program Files/qemu/qemu-system-x86_64.exe"
IMAGE="output/alpine-ram.img"
OVMF_VARS="boot/efivars/edk2-i386-vars.fd"
OVMF_CODE="boot/ovmf_code.fd"
RESULTS="output/task4-qemu-test-results.txt"

mkdir -p output

echo "=== Portable Home OS QEMU Boot Test ===" | tee "$RESULTS"
echo "Date: $(date '+%Y-%m-%d %H:%M:%S')" | tee -a "$RESULTS"
echo "Image: $IMAGE" | tee -a "$RESULTS"
echo "QEMU: $($QEMU --version 2>&1 | head -1)" | tee -a "$RESULTS"
echo

if [ ! -f "$IMAGE" ]; then
  echo "ERROR: Image not found: $IMAGE" | tee -a "$RESULTS"
  exit 1
fi

if [ ! -f "$QEMU" ]; then
  echo "ERROR: QEMU not found: $QEMU" | tee -a "$RESULTS"
  exit 1
fi

# Test 1: q35 + BIOS (SYSLINUX)
echo "--- Test 1: q35 + BIOS (SYSLINUX) ---" | tee -a "$RESULTS"
BIOS_LOG="output/task4-bios-serial.log"
rm -f "$BIOS_LOG"

# Boot with BIOS, capture serial for 3 minutes
timeout 180 "$QEMU" \
  -machine q35 \
  -cpu qemu64 \
  -m 2G \
  -drive file="$IMAGE",format=raw,index=0 \
  -net nic -net user,hostfwd=tcp::5555-:22 \
  -nographic \
  -serial file:"$BIOS_LOG" \
  -monitor none \
  -display none \
  -no-reboot \
  2>&1 | tee -a output/task4-bios-stderr.log &

QEMU_PID=$!
echo "  QEMU PID: $QEMU_PID" | tee -a "$RESULTS"
echo "  Waiting 180s for boot..." | tee -a "$RESULTS"
sleep 180

# Check if boot succeeded
if grep -q "localhost login:" "$BIOS_LOG" 2>/dev/null; then
  echo "  ✓ PASS: Reached login prompt" | tee -a "$RESULTS"
else
  echo "  ✗ FAIL: No login prompt found" | tee -a "$RESULTS"
fi

if grep -q "\[homeos\] state:" "$BIOS_LOG" 2>/dev/null; then
  echo "  ✓ PASS: State machine started" | tee -a "$RESULTS"
  # Extract state progression
  echo "  State progression:" | tee -a "$RESULTS"
  grep "\[homeos\] state:" "$BIOS_LOG" | tail -5 | sed 's/^/    /' | tee -a "$RESULTS"
else
  echo "  ✗ FAIL: State machine did not start" | tee -a "$RESULTS"
fi

# Kill QEMU if still running
if kill -0 $QEMU_PID 2>/dev/null; then
  kill $QEMU_PID 2>/dev/null || true
  sleep 2
fi
echo

# Test 2: q35 + UEFI (GRUB)
echo "--- Test 2: q35 + UEFI (GRUB) ---" | tee -a "$RESULTS"
UEFI_LOG="output/task4-uefi-serial.log"
rm -f "$UEFI_LOG"

# Fresh OVMF vars copy (critical: never reuse stale vars)
FRESH_VARS="output/task4-ovmf-vars.fd"
cp -f "$OVMF_VARS" "$FRESH_VARS"

# Boot with UEFI, capture serial for 3 minutes
timeout 180 "$QEMU" \
  -machine q35 \
  -cpu qemu64 \
  -m 2G \
  -drive if=pflash,format=raw,unit=0,file="$OVMF_CODE",readonly=on \
  -drive if=pflash,format=raw,unit=1,file="$FRESH_VARS" \
  -drive file="$IMAGE",format=raw,index=0 \
  -net nic -net user,hostfwd=tcp::5556-:22 \
  -nographic \
  -serial file:"$UEFI_LOG" \
  -monitor none \
  -display none \
  -no-reboot \
  2>&1 | tee -a output/task4-uefi-stderr.log &

QEMU_PID=$!
echo "  QEMU PID: $QEMU_PID" | tee -a "$RESULTS"
echo "  Waiting 180s for boot..." | tee -a "$RESULTS"
sleep 180

# Check if boot succeeded
if grep -q "localhost login:" "$UEFI_LOG" 2>/dev/null; then
  echo "  ✓ PASS: Reached login prompt" | tee -a "$RESULTS"
else
  echo "  ✗ FAIL: No login prompt found" | tee -a "$RESULTS"
fi

if grep -q "\[homeos\] state:" "$UEFI_LOG" 2>/dev/null; then
  echo "  ✓ PASS: State machine started" | tee -a "$RESULTS"
  # Extract state progression
  echo "  State progression:" | tee -a "$RESULTS"
  grep "\[homeos\] state:" "$UEFI_LOG" | tail -5 | sed 's/^/    /' | tee -a "$RESULTS"
else
  echo "  ✗ FAIL: State machine did not start" | tee -a "$RESULTS"
fi

# Kill QEMU if still running
if kill -0 $QEMU_PID 2>/dev/null; then
  kill $QEMU_PID 2>/dev/null || true
  sleep 2
fi
echo

# Summary
echo "=== Summary ===" | tee -a "$RESULTS"
BIOS_PASS=***
UEFI_PASS=***

if grep -q "localhost login:" "$BIOS_LOG" 2>/dev/null && \
   grep -q "\[homeos\] state:" "$BIOS_LOG" 2>/dev/null; then
  BIOS_PASS=***
  echo "BIOS boot: PASS" | tee -a "$RESULTS"
else
  echo "BIOS boot: FAIL" | tee -a "$RESULTS"
fi

if grep -q "localhost login:" "$UEFI_LOG" 2>/dev/null && \
   grep -q "\[homeos\] state:" "$UEFI_LOG" 2>/dev/null; then
  UEFI_PASS=***
  echo "UEFI boot: PASS" | tee -a "$RESULTS"
else
  echo "UEFI boot: FAIL" | tee -a "$RESULTS"
fi

echo
echo "Logs:" | tee -a "$RESULTS"
echo "  BIOS: $BIOS_LOG ($(wc -l < "$BIOS_LOG" 2>/dev/null || echo 0) lines)" | tee -a "$RESULTS"
echo "  UEFI: $UEFI_LOG ($(wc -l < "$UEFI_LOG" 2>/dev/null || echo 0) lines)" | tee -a "$RESULTS"

if [ "$BIOS_PASS" = "yes" ] && [ "$UEFI_PASS" = "yes" ]; then
  echo
  echo "✓ Both BIOS and UEFI boot paths verified" | tee -a "$RESULTS"
  exit 0
else
  echo
  echo "✗ One or more boot paths failed" | tee -a "$RESULTS"
  exit 1
fi