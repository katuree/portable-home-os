#!/usr/bin/env python3
"""esp_guard.py — checksum guard for p1 (the ESP) of output/alpine-ram.img.

Rule #1: after mk_esp.py builds+injects p1, NOTHING else may touch p1.
This turns that rule into code:

  esp_guard.write(disk, p1_start, p1_sectors)   -> writes <disk>.p1-sha256
  esp_guard.check(disk, p1_start, p1_sectors)   -> returns True/False
  esp_guard.require(disk, p1_start, p1_sectors) -> raises RuntimeError on mismatch

Sidecar format: "<hex sha256>  p1@<start_sector>+<sector_count>"
Call esp_guard.require() at the TOP of any script that boots or inspects the
disk image, so a stale/overwritten p1 fails immediately instead of costing a
QEMU boot cycle.
"""
import hashlib, os

SECTOR = 512


def sidecar(disk):
    return disk + ".p1-sha256"


def digest(disk, p1_start, p1_sectors):
    h = hashlib.sha256()
    with open(disk, "rb") as f:
        f.seek(p1_start * SECTOR)
        remaining = p1_sectors * SECTOR
        while remaining > 0:
            chunk = f.read(min(remaining, 1 << 20))
            if not chunk:
                break
            h.update(chunk)
            remaining -= len(chunk)
    return h.hexdigest()


def write(disk, p1_start, p1_sectors):
    d = digest(disk, p1_start, p1_sectors)
    with open(sidecar(disk), "w") as f:
        f.write(f"{d}  p1@{p1_start}+{p1_sectors}\n")
    return d


def canonical(disk, p1_start, p1_sectors):
    """Lock for writers: raise unless the CURRENT p1 matches the sidecar (or
    no sidecar exists yet). Canonical writers call this BEFORE injecting, so
    any p1 written by an unregistered/retired tool makes the next legit write
    fail loudly instead of silently winning a write race. mk_esp.py is the
    only registered writer; retired prototypes live in scripts/archive/."""
    path = sidecar(disk)
    if not os.path.exists(path):
        return  # first write ever: nothing to contradict
    want = open(path).read().split()[0].strip().lower()
    got = digest(disk, p1_start, p1_sectors)
    if want != got:
        raise RuntimeError(
            f"esp_guard.canonical: p1 of {os.path.basename(disk)} was last "
            f"written by something other than mk_esp.py (sidecar={want[:12]}… "
            f"disk={got[:12]}…). Refusing to inject. Rebuild p1 from scratch "
            "with mk_esp.py after restoring a known-good base image, and "
            "check scripts/ for un-retired second writers.")


def check(disk, p1_start, p1_sectors):
    """True = p1 matches the sidecar. False = mismatch/missing sidecar."""
    path = sidecar(disk)
    if not os.path.exists(path):
        return False
    try:
        want = open(path).read().split()[0].strip().lower()
    except (IndexError, OSError):
        return False
    return want == digest(disk, p1_start, p1_sectors)


def require(disk, p1_start, p1_sectors):
    """Raise RuntimeError with a rebuild instruction unless p1 matches."""
    path = sidecar(disk)
    if not os.path.exists(path):
        raise RuntimeError(
            f"esp_guard: no sidecar ({path}). Rebuild p1 with mk_esp.py "
            "(which writes the checksum) before touching the image.")
    want = open(path).read().split()[0].strip().lower()
    got = digest(disk, p1_start, p1_sectors)
    if want != got:
        raise RuntimeError(
            f"esp_guard: p1 of {os.path.basename(disk)} was modified since "
            f"the last mk_esp.py run (sidecar={want[:12]}… disk={got[:12]}…). "
            "Rebuild+inject with mk_esp.py first; do NOT boot this image.")
