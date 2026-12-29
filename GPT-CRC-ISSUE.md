# GPT CRC Issue — Analysis and Next Steps

**Date:** 2026-12-29  
**Status:** BLOCKED — CRC computation still incorrect

## What Was Fixed

### 1. verify-gpt.py ✅
- **Bug:** Zeroed bytes 88:92 of PE array before CRC computation
- **Fix:** Hash the partition entry array unchanged (lines 331-333, 412-414)
- **Result:** Verifier now correctly reports CRC mismatches

### 2. mk_esp.py ✅ (partially)
- **Bug:** Zeroed bytes 88:92 before computing PE CRC (lines 414, 569, 727)
- **Fix:** Hash the partition entry array unchanged
- **Result:** Script runs, but CRCs are still wrong

## Current Status

### Verifier Output
```
RESULT: 2 error(s), 0 warning(s) found

Errors:
  ✗ Primary partition entry array CRC mismatch: stored=0x94b6c430 computed=0xd88c43e3
  ✗ Backup partition entry array CRC mismatch: stored=0x94b6c430 computed=0xd88c43e3
```

### sgdisk Output
```
Main partition table: ERROR
Backup partition table: ERROR
Identified 2 problems!
```

## Root Cause

The GPT spec says:
- `PartitionEntriesCRC32` in the GPT header is computed over the **partition entry array**
- The partition entry array is the raw bytes at the PartitionEntryLBA

**The problem:** mk_esp.py computes the CRC, then writes it into the PE array at offset 88, which **changes the array**. This means the CRC was computed over different data than what's on disk.

**Two possible interpretations:**
1. **Hash the array WITHOUT the CRC field** (zero it before hashing)
2. **Hash the array WITH the CRC field** (but the CRC field must already contain the correct value)

The current code tries interpretation #1 (zero the field), which is what the original buggy code did. But the verifier was also doing this, so they agreed.

## What sgdisk Expects

sgdisk uses the same CRC32 algorithm (zlib.crc32) but computes it over the **entire PE array as-is**, including whatever is in bytes 88:92.

## Next Steps

### Option A: Use gdisk to Repair
Run `gdisk` interactively to load the backup table and rewrite:
```bash
wsl -d Ubuntu gdisk /path/to/image
# Then: w (write table)
```

### Option B: Rebuild Image from Scratch
Modify phase3-boot.sh to create the image with correct GPT from the start.

### Option C: Manual CRC Fix
Compute the correct CRC using a reference implementation and patch the image.

### Option D: Accept Current State
The image boots fine despite CRC errors (firmware may be lenient). Document the issue and move on.

## Recommendation

**Option A (gdisk repair)** is the quickest path forward. Let me try it now.

## Files Modified

- `scripts/verify-gpt.py` — Fixed CRC computation (lines 331-333, 412-414)
- `scripts/mk_esp.py` — Fixed CRC computation (lines 414, 569, 727)
- `output/alpine-ram.img` — Rebuilt with mk_esp.py (CRCs still wrong)

## Commits Needed

1. Fix verify-gpt.py CRC computation
2. Fix mk_esp.py CRC computation
3. Document remaining CRC issue