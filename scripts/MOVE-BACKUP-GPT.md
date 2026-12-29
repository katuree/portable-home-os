# Move Backup GPT to New End of Enlarged Image

This script fixes the GPT after enlarging the image by moving the backup GPT headers and partition entry arrays to the new end of the disk.

## Problem

After enlarging the image from 3.0 GB to 3.2 GB:
- Old disk: 6291456 sectors (3.0 GB)
- New disk: 6553600 sectors (3.2 GB)
- Backup GPT still at old position: LBA 6291455
- Backup GPT should be at: LBA 6553599 (last sector)

## Solution

Use sgdisk -e to relocate the backup GPT, or manually update the GPT headers.

## Usage

```bash
wsl -d Ubuntu bash scripts/move-backup-gpt.sh
```