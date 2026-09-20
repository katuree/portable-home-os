#!/bin/bash
# run-matrix.sh — Phase 9 driver: run every boot combo sequentially.
# Kills any leftover QEMU between combos (serial ports are singletons).
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd -W)"
cd "$ROOT"
: > output/matrix-results.txt
for combo in q35-bios q35-uefi pc-bios pc-uefi; do
  # make sure ports are free
  for pid in $(tasklist | grep -i qemu | awk '{print $2}'); do
    taskkill /PID "$pid" /F >/dev/null 2>&1 || true
  done
  sleep 3
  bash scripts/boot-matrix.sh "$combo"
done
echo "=== matrix done ==="
cat output/matrix-results.txt
