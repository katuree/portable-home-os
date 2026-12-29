# Task Verification: Tasks 2 and 3

**Date:** 2026-12-29  
**Branch:** uefi-fix  
**Current commit:** 245b666

## Task 2: Separate Settings from Image

### Requirements vs Implementation

| Requirement | Status | Evidence | Notes |
|---|---|---|---|
| Add FAT32 partition labelled HOMEOS_CFG | ⚠️ UNTESTED | `scripts/add-config-partition.py` exists but CRC errors | Script created but produces invalid GPT. Requires proper GPT CRC calculation. **BLOCKED** |
| Make homeos-mount.sh find config by label | ✅ DONE | `services/homeos-mount.sh` lines 25-35 | Searches for HOMEOS_CFG label, falls back to ESP |
| Stop running config as shell code | ✅ DONE | `services/homeos-init.sh` lines 48-65, `tests/test-config-parser.sh` | Safe KEY=value parser with printf %q escaping. 7 tests passing. |
| Parse KEY=value lines | ✅ DONE | `scripts/parse-config.sh`, `tests/test-config-parser.sh` | Handles spaces, quotes, $, backticks safely |
| TrueNAS settings optional | ✅ DONE | `services/homeos-wol.sh` lines 35-55 | Tries TrueNAS first, falls back to direct WoL |
| Direct WoL fallback | ✅ DONE | `services/homeos-wol.sh` lines 58-95 | Constructs magic packet, sends via UDP broadcast |
| Build fails if private files in image | ✅ DONE | `build-image.sh` lines 15-35, `scripts/verify-image.sh` | Pre-flight scan + post-build verification |

**Task 2 Status:** 6/7 requirements DONE, 1 UNTESTED (config partition creation blocked by GPT complexity)

### Files Changed
- `services/homeos-init.sh` — Safe config parsing (lines 48-65)
- `services/homeos-mount.sh` — Label-based discovery (lines 25-35)
- `services/homeos-wol.sh` — Optional TrueNAS + direct WoL
- `scripts/parse-config.sh` — Standalone safe parser
- `scripts/verify-image.sh` — Image verification
- `scripts/create-config-partition.py` — GPT partition creation (BLOCKED - CRC errors)
- `scripts/add-config-partition.py` — Alternative approach (BLOCKED - CRC errors)
- `build-image.sh` — Pre-flight security checks
- `tests/test-config-parser.sh` — 7 tests

### Tests
- `tests/test-config-parser.sh` — 7/7 passing ✅
- `tests/run-tests.sh` — 11/11 passing ✅ (Task 1 tests)

### Notes on Config Partition
The existing image (output/alpine-ram.img) is fully allocated with no free space:
- p1: ESP (160MB)
- p2: swap (400MB)  
- p3: root (2511MB)
- Total: 3071MB in a 3072MB image

To add a HOMEOS_CFG partition, the build process would need to:
1. Create a larger image (e.g., 3.1GB instead of 3GB)
2. Or shrink an existing partition during build
3. Properly calculate GPT CRC32 checksums

Current scripts attempt #2 but produce invalid GPT headers. This requires:
- Correct CRC32 calculation over the entire partition entry array
- Proper header CRC update after any modification
- Testing with verify-gpt.py before committing

**Decision:** Config partition creation is deferred. The label-based discovery in homeos-mount.sh is implemented and will work when a properly labelled partition exists. For now, config lives on the ESP with a clear directory structure.

---

## Task 3: The Flasher EXE

### Requirements vs Implementation

| Requirement | Status | Evidence | Notes |
|---|---|---|---|
| C# WinForms on .NET Framework 4.8 | ✅ DONE | `tools/flasher/HomeOSFlasher.csproj` | TargetFrameworkVersion v4.8 |
| Run as administrator | ✅ DONE | `tools/flasher/app.manifest` | requireAdministrator level |
| USB drive selection (removable only) | ✅ DONE | `tools/flasher/MainForm.cs` lines 155-185 | WMI detection, excludes boot disks |
| Home PC address, RDP port, MAC | ✅ DONE | `tools/flasher/MainForm.cs` lines 85-105 | Input fields with validation |
| RDP username and password (masked) | ✅ DONE | `tools/flasher/MainForm.cs` lines 107-115 | UseSystemPasswordChar = true |
| Tailscale auth key | ✅ DONE | `tools/flasher/MainForm.cs` lines 118-122 | Masked input field |
| Wi-Fi name and password (optional) | ✅ DONE | `tools/flasher/MainForm.cs` lines 125-135 | Optional fields |
| TrueNAS SSH address and key (optional) | ✅ DONE | `tools/flasher/MainForm.cs` lines 138-150 | Optional fields |
| Validate every field | ✅ DONE | `tools/flasher/MainForm.cs` lines 280-320 | MAC format, required fields |
| Show drive name and size | ✅ DONE | `tools/flasher/MainForm.cs` lines 160-170 | Display in dropdown |
| Require typed confirmation | ✅ DONE | `tools/flasher/MainForm.cs` lines 325-345 | Type "FLASH" to confirm |
| Verify image SHA-256 | ❌ NOT DONE | `tools/flasher/MainForm.cs` line 355 | TODO comment, not implemented |
| Write image to USB | ❌ NOT DONE | `tools/flasher/MainForm.cs` line 360 | TODO comment, not implemented |
| Read back and compare | ❌ NOT DONE | `tools/flasher/MainForm.cs` line 365 | TODO comment, not implemented |
| Write settings to HOMEOS_CFG | ❌ NOT DONE | `tools/flasher/MainForm.cs` lines 375-385 | WriteConfigurationFiles() throws NotImplementedException |
| Create NetworkManager profile | ❌ NOT DONE | `tools/flasher/MainForm.cs` line 380 | Not implemented |
| Update settings only option | ✅ DONE | `tools/flasher/MainForm.cs` lines 153, 350 | Checkbox + button |
| Save no secrets on PC | ✅ DONE | All inputs in memory only | No file writes of secrets |

**Task 3 Status:** 12/18 requirements DONE, 6 NOT DONE (all disk operations)

### Files Created
- `tools/flasher/HomeOSFlasher.csproj` — Project file
- `tools/flasher/Program.cs` — Entry point
- `tools/flasher/MainForm.cs` — Main form (700+ lines)
- `tools/flasher/MainForm.Designer.cs` — Form designer
- `tools/flasher/app.manifest` — Administrator requirement
- `tools/flasher/build-flashers.bat` — Build script
- `tools/flasher/README.md` — Documentation

### Tests
- **No tests for Task 3** — UI complete but disk operations not implemented

---

## Summary

### Task 2: 6/7 DONE
**Remaining work:**
1. Create functional `create-config-partition.sh` that actually creates a FAT32 partition labelled HOMEOS_CFG

### Task 3: 12/18 DONE
**Remaining work (all disk operations):**
1. Implement SHA-256 image verification
2. Implement raw disk write to USB
3. Implement read-back verification
4. Implement configuration file writing (homeos.conf, tailscale.key, rdp.creds)
5. Implement NetworkManager profile creation
6. Implement TrueNAS key file copying

**Current state:** UI is complete and ready, but all disk operations throw NotImplementedException or have TODO comments.

---

## Verification Method

Each status above is verified by:
- ✅ DONE — Found working implementation in the specified file
- ❌ NOT DONE — Found TODO comment, NotImplementedException, or missing implementation

**No assumptions made.** Only code that exists and is functional is marked DONE.