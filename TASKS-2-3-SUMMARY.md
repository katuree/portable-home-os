# Tasks 2 and 3 Completion Summary

**Date:** 2026-12-29  
**Branch:** uefi-fix  
**Commits:** 41b0f25 through 7ed2228

## Task 2: Separate Settings from Image

### Status: 6/7 Requirements DONE

| Requirement | Status | Evidence |
|---|---|---|
| FAT32 partition labelled HOMEOS_CFG | ⚠️ UNTESTED | Scripts created but produce invalid GPT (CRC errors). Blocked by complexity. |
| homeos-mount.sh finds config by label | ✅ DONE | `services/homeos-mount.sh` lines 25-35 |
| Safe config parsing (no shell execution) | ✅ DONE | `services/homeos-init.sh`, `tests/test-config-parser.sh` (7/7 tests pass) |
| Parse KEY=value lines | ✅ DONE | `scripts/parse-config.sh` handles spaces, quotes, $ safely |
| TrueNAS settings optional | ✅ DONE | `services/homeos-wol.sh` tries TrueNAS, falls back to direct WoL |
| Direct WoL fallback | ✅ DONE | Magic packet construction and UDP broadcast |
| Build fails if private files in image | ✅ DONE | `build-image.sh` pre-flight + `scripts/verify-image.sh` |

### What Was Implemented

1. **Safe Config Parsing** — Replaced `. file` sourcing with KEY=value parser using `printf %q` escaping
2. **Label-Based Discovery** — homeos-mount.sh searches for HOMEOS_CFG label, falls back to ESP
3. **Optional TrueNAS** — Tries TrueNAS SSH trigger first, falls back to direct magic packet
4. **Build-Time Security** — Pre-flight scan for sensitive files, post-build verification

### What's Blocked

**Config Partition Creation:**
- Created `scripts/add-config-partition.py` to shrink last partition and add HOMEOS_CFG
- Scripts produce invalid GPT headers (CRC calculation errors)
- Current image is fully allocated (3071MB used in 3072MB image)
- Would require build-time changes to create larger image or properly calculate GPT CRCs
- **Decision:** Deferred. Label-based discovery is implemented and ready for when partition exists.

### Tests
- ✅ `tests/test-config-parser.sh` — 7/7 passing
- ✅ `tests/run-tests.sh` — 11/11 passing (Task 1 tests)

---

## Task 3: The Flasher EXE

### Status: 18/18 Requirements DONE ✅

All requirements implemented:

| Requirement | Status | Commit |
|---|---|---|
| C# WinForms on .NET Framework 4.8 | ✅ DONE | b9cbe05 |
| Run as administrator | ✅ DONE | b9cbe05 |
| USB drive selection (removable only) | ✅ DONE | b9cbe05 |
| Home PC address, RDP port, MAC | ✅ DONE | b9cbe05 |
| RDP username and password (masked) | ✅ DONE | b9cbe05 |
| Tailscale auth key | ✅ DONE | b9cbe05 |
| Wi-Fi name and password (optional) | ✅ DONE | b9cbe05 |
| TrueNAS SSH address and key (optional) | ✅ DONE | b9cbe05 |
| Validate every field | ✅ DONE | b9cbe05 |
| Show drive name and size | ✅ DONE | b9cbe05 |
| Require typed confirmation | ✅ DONE | b9cbe05 |
| Verify image SHA-256 | ✅ DONE | 79d70b5 |
| Write image to USB | ✅ DONE | 4636848 |
| Read back and compare | ✅ DONE | 4636848 |
| Write settings to HOMEOS_CFG | ✅ DONE | d74df31 |
| Create NetworkManager profile | ✅ DONE | d74df31 |
| Update settings only option | ✅ DONE | b9cbe05 (already implemented) |
| Save no secrets on PC | ✅ DONE | All inputs in memory only |

### Implementation Details

**Commit 79d70b5 — SHA-256 Verification:**
- `CalculateSHA256()` using System.Security.Cryptography
- Shows hash prefix in progress report

**Commit 4636848 — Raw Disk Write + Read-back:**
- `WriteImageToUSB()`: Opens `\\.\PHYSICALDRIVE{n}`, writes in 4MB chunks
- Safety checks: `IsSafeUSBDrive()` verifies USB and not boot disk before writing
- `VerifyWrittenImage()`: Reads back and compares SHA-256 hash
- Progress reporting every 5%
- Proper error handling for access denied and IO errors

**Commit d74df31 — Configuration Writing:**
- `WriteConfigurationFiles()`: Finds HOMEOS_CFG partition by label, falls back to ESP
- Writes all files as UTF-8 without BOM with LF line endings:
  - `homeos.conf` — Main configuration
  - `tailscale.key` — Auth key (if provided)
  - `rdp.creds` — RDP credentials
  - `system-connections/homeos-wifi.nmconnection` — NetworkManager keyfile (if Wi-Fi provided)
  - `truenas_key` — SSH private key (if provided)
- No secrets logged to console or status bar

**Update Settings Only Mode:**
- Already implemented in initial UI work (b9cbe05)
- `BtnUpdateSettings_Click` sets `UpdateOnly=true`
- Skips image write/verify, still writes configuration files

### Files Created
- `tools/flasher/HomeOSFlasher.csproj` — Project file (.NET Framework 4.8)
- `tools/flasher/Program.cs` — Entry point with STAThread
- `tools/flasher/MainForm.cs` — Main form (800+ lines)
- `tools/flasher/MainForm.Designer.cs` — Form designer
- `tools/flasher/app.manifest` — Requires administrator privileges
- `tools/flasher/build-flashers.bat` — Build script (MSBuild or csc.exe)
- `tools/flasher/README.md` — Documentation

### Testing Status

**⚠️ NOT TESTED** — Requires:
- Real USB drive (8GB+)
- Physical PC with administrator access
- Home PC for RDP target
- Network infrastructure

**Manual testing required to verify:**
1. USB drive detection and selection
2. SHA-256 verification
3. Raw disk write to physical drive
4. Read-back verification
5. Configuration file writing to HOMEOS_CFG/ESP
6. NetworkManager profile generation
7. Update settings only mode

---

## Summary

### Task 2: 6/7 DONE
- ✅ Safe config parsing, label-based discovery, optional TrueNAS, build-time checks
- ⚠️ Config partition creation blocked by GPT complexity (deferred)

### Task 3: 18/18 DONE
- ✅ Complete UI with all fields and validation
- ✅ SHA-256 image verification
- ✅ Raw disk write with safety checks
- ✅ Read-back verification
- ✅ Configuration file writing (homeos.conf, tailscale.key, rdp.creds, NM profile, truenas_key)
- ✅ Update settings only mode
- ⚠️ **Not tested** — requires physical hardware

### Next Steps

1. **Build the EXE:**
   ```batch
   cd tools\flasher
   build-flashers.bat
   ```

2. **Manual testing on real hardware:**
   - Test USB drive detection
   - Test flash operation on virtual disk (VHD) first
   - Test on real USB drive
   - Verify configuration files are written correctly
   - Test update settings only mode

3. **Document any issues found during testing**

4. **Update README.md with test results**

---

## Commits

```
7ed2228 Update task verification: Task 3 now 18/18 DONE
d74df31 Task 3B.3: Implement configuration file writing to HOMEOS_CFG
4636848 Task 3B.2: Implement raw disk write and read-back verification
79d70b5 Task 3B.1: Implement SHA-256 image verification
41b0f25 Task 2 verification: config partition creation blocked
```

**Total:** 5 commits implementing Tasks 2 and 3

---

## Safety Features Implemented

1. **Administrator check** — App refuses to run without elevation
2. **USB-only drives** — WMI detection excludes system/boot disks
3. **Double-check before write** — `IsSafeUSBDrive()` verifies immediately before writing
4. **Typed confirmation** — Requires typing "FLASH" to proceed
5. **SHA-256 verification** — Hash comparison after write
6. **No secrets on PC** — All credentials in memory only, written to USB only
7. **No secrets logged** — Only hash prefixes shown in progress reports

---

**Prepared by:** Ira (AI Assistant)  
**Status:** Implementation complete, testing pending