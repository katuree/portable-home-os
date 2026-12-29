# Task 2: Separate Settings from Image — Implementation Summary

## Overview
Task 2 separates configuration from the boot image, implements safe config parsing to prevent shell injection, and makes TrueNAS settings optional with direct Wake-on-LAN fallback.

## Changes Implemented

### 1. Safe Config Parsing (No Shell Execution)
**Problem:** Config files were sourced with `. file`, allowing shell injection via values like `INJECTION=$(whoami)`.

**Solution:** Implemented a safe KEY=value parser that:
- Parses KEY=value lines without executing them as shell code
- Handles spaces, quotes, and special characters ($, `, ", ') safely
- Uses `printf %q` to escape values for shell-safe export
- Validates keys (must be valid shell identifiers)
- Skips comments and malformed lines

**Files:**
- `scripts/parse-config.sh` — Standalone safe parser
- `services/homeos-init.sh` — Inline parser replaces `. "$CONF"`
- `services/homeos-mount.sh` — Safe parser for config copying
- `tests/test-config-parser.sh` — 7 comprehensive tests (all passing)

**Test Coverage:**
- ✓ Basic KEY=value parsing
- ✓ Comments and empty lines skipped
- ✓ Spaces in values escaped correctly
- ✓ Special characters ($, quotes) escaped
- ✓ Malformed lines skipped
- ✓ Injection prevention ($(cmd) and `cmd` escaped, not executed)

### 2. Label-Based Config Partition Discovery
**Problem:** Config files lived on the ESP (p1) alongside boot files, mixing concerns.

**Solution:** Updated `homeos-mount.sh` to:
1. **Preferred:** Find partition by label `HOMEOS_CFG` (FAT32, Windows-accessible)
2. **Fallback:** Check if ESP is already mounted at `/boot/efi` and has config
3. **Fallback:** Scan FAT32 partitions for config files

**Future Work:** Create a dedicated FAT32 partition labelled `HOMEOS_CFG` that Windows can open for easy config editing. The script `scripts/create-config-partition.sh` documents the approach but requires partition table modification (complex for GPT images).

### 3. Optional TrueNAS with Direct WoL Fallback
**Problem:** Wake-on-LAN required TrueNAS SSH trigger, which failed if TrueNAS was unreachable or not configured.

**Solution:** Updated `homeos-wol.sh` to:
1. **Try TrueNAS first** (if `WOL_TRUENAS_SSH` is configured and key is readable)
2. **Fall back to direct magic packet** (always available, works on same LAN)

**Direct WoL Implementation:**
- Constructs magic packet (6x FF + 16x MAC)
- Sends via UDP broadcast on ports 9 and 7
- Tries multiple broadcast addresses (255.255.255.255, common subnets)
- Uses `nc` or `python3` for UDP send

**Benefit:** Works without TrueNAS on the same LAN; TrueNAS provides cross-subnet wake capability.

### 4. Build-Time Security Checks
**Problem:** No verification that sensitive files or placeholder values weren't in the image.

**Solution:** Added pre-flight checks to `build-image.sh`:
- Scans `services/` and `config/` for sensitive files (*.key, *.creds, truenas_key)
- Checks for placeholder values (<HOME_PC_MAC>, <TRUENAS_IP>, etc.)
- Build fails with clear error if any found

**Verification Script:** `scripts/verify-image.sh` checks the output image for:
- Sensitive files (tailscale.key, rdp.creds, truenas_key, .ssh/, id_rsa)
- Placeholder values in the raw image
- Real sensitive values (MAC, IPs, hostnames from the Downloads backup)
- Unsafe config sourcing patterns in homeos-init.sh

### 5. Config Partition Script (Documentation)
**File:** `scripts/create-config-partition.sh`

Documents the approach for creating a dedicated FAT32 config partition. Currently exits with guidance because:
- GPT partition table modification is complex
- Requires adding a new partition entry and updating backup GPT
- For now, config lives on ESP (p1) with clear structure

**Recommended Future Approach:**
- Add a 4th partition (p4) to the image: small FAT32 (e.g., 64MB) labelled HOMEOS_CFG
- Place after the existing partitions, before the end of disk
- Update GPT partition entries and backup GPT
- Format as FAT32 with label HOMEOS_CFG
- Windows can open this partition for easy config editing

## Security Improvements

1. **No Shell Injection:** Config values are never executed as shell code
2. **Safe Escaping:** All special characters are properly escaped via `printf %q`
3. **Build Verification:** Sensitive files and placeholder values caught before build
4. **Image Verification:** Output image checked for leaks before deployment
5. **Optional Secrets:** TrueNAS not required; direct WoL works without it

## Testing

All tests passing:
- `tests/test-config-parser.sh` — 7/7 passed
- `tests/run-tests.sh` — 11/11 passed (Task 1 tests still working)

## Migration Notes

For existing deployments:
1. Config files still work on ESP (p1) — no immediate changes required
2. To use a dedicated config partition:
   - Create a FAT32 partition labelled HOMEOS_CFG
   - Copy config files to it
   - homeos-mount.sh will discover it automatically
3. TrueNAS is now optional — direct WoL works on same LAN without it

## Files Changed

- `services/homeos-init.sh` — Safe config parsing
- `services/homeos-mount.sh` — Label-based discovery
- `services/homeos-wol.sh` — Optional TrueNAS + direct WoL
- `scripts/parse-config.sh` — New: standalone safe parser
- `scripts/verify-image.sh` — New: image verification
- `scripts/create-config-partition.sh` — New: documentation
- `build-image.sh` — New: pre-flight security checks
- `tests/test-config-parser.sh` — New: 7 tests

## Commit

**Commit:** 7cd10a3 "Task 2: separate settings from image, safe config parsing, optional TrueNAS"

**Branch:** uefi-fix

**Status:** Ready for Task 3