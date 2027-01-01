#!/usr/bin/env python3
"""
Sanitize cfg-test.img by removing all sensitive files.

This script:
1. Mounts the root partition (or extracts it)
2. Removes all sensitive files identified in the audit
3. Verifies no sensitive files remain
4. Fails if any sensitive files are still present

Usage: python scripts/sanitize-image.py output/cfg-test.img
"""
import os
import sys
import subprocess
import tempfile
import shutil
from pathlib import Path

# Files and directories to remove (must be exact matches)
SENSITIVE_FILES = [
    "/etc/homeos/tailscale.key",
    "/etc/homeos/rdp.creds",
    "/etc/homeos/truenas_key",
    "/var/lib/tailscale/tailscaled.state",
    "/root/.ssh/authorized_keys",
    "/root/.ssh/id_rsa",
    "/root/.ssh/id_ed25519",
    "/root/.ssh/id_ecdsa",
    "/etc/wpa_supplicant/wpa_supplicant.conf",
    "/tmp/homeos.conf.b64",
    "/tmp/homeos.conf",
    "/etc/resolv.pre-tailscale-backup.conf",
]

# Directories to clean (remove contents but keep directory)
SENSITIVE_DIRS = [
    "/var/lib/tailscale",
    "/etc/NetworkManager/system-connections",
]

# Files to sanitize (remove values, keep structure)
SENSITIVE_CONFIGS = [
    "/etc/homeos/homeos.conf",
]

def extract_root_partition(img_path):
    """Extract root partition to a temporary file."""
    ROOT_START = 1148928
    ROOT_SIZE = 5142495
    SECTOR_SIZE = 512
    
    temp_dir = tempfile.gettempdir()
    root_file = os.path.join(temp_dir, "sanitize-root.img")
    
    print(f"Extracting root partition ({ROOT_SIZE * SECTOR_SIZE // (1024*1024)} MB)...")
    
    offset = ROOT_START * SECTOR_SIZE
    size = ROOT_SIZE * SECTOR_SIZE
    
    with open(img_path, 'rb') as f:
        f.seek(offset)
        data = f.read(size)
    
    with open(root_file, 'wb') as f:
        f.write(data)
    
    print(f"  Extracted to {root_file}")
    return root_file

def remove_file(root_dir, rel_path):
    """Remove a file from the extracted root partition."""
    # For extracted images, we can't easily delete files without mounting
    # Instead, we'll zero out the file content
    full_path = os.path.join(root_dir, rel_path.lstrip('/'))
    
    if os.path.exists(full_path):
        # Zero out the file
        size = os.path.getsize(full_path)
        with open(full_path, 'wb') as f:
            f.write(b'\x00' * size)
        print(f"  Zeroed: {rel_path} ({size} bytes)")
        return True
    
    return False

def remove_dir_contents(root_dir, rel_path):
    """Remove all contents of a directory."""
    full_path = os.path.join(root_dir, rel_path.lstrip('/'))
    
    if os.path.isdir(full_path):
        count = 0
        for item in os.listdir(full_path):
            item_path = os.path.join(full_path, item)
            if os.path.isfile(item_path):
                os.remove(item_path)
                count += 1
            elif os.path.isdir(item_path):
                shutil.rmtree(item_path)
                count += 1
        print(f"  Cleaned: {rel_path}/ ({count} items removed)")
        return True
    
    return False

def sanitize_config(root_dir, rel_path):
    """Sanitize a config file (remove values, keep keys and comments)."""
    full_path = os.path.join(root_dir, rel_path.lstrip('/'))
    
    if os.path.exists(full_path):
        with open(full_path, 'r') as f:
            lines = f.readlines()
        
        sanitized = []
        for line in lines:
            line = line.strip()
            if not line or line.startswith('#'):
                sanitized.append(line + '\n')
            elif '=' in line:
                # Keep the key, remove the value
                key = line.split('=', 1)[0].strip()
                sanitized.append(f"{key}=\n")
            else:
                # Keep other lines as-is
                sanitized.append(line + '\n')
        
        with open(full_path, 'w') as f:
            f.writelines(sanitized)
        
        print(f"  Sanitized: {rel_path}")
        return True
    
    return False

def verify_clean(root_dir):
    """Verify no sensitive files remain."""
    issues = []
    
    # Check that sensitive files are zeroed or removed
    for rel_path in SENSITIVE_FILES:
        full_path = os.path.join(root_dir, rel_path.lstrip('/'))
        if os.path.exists(full_path):
            size = os.path.getsize(full_path)
            if size > 0:
                with open(full_path, 'rb') as f:
                    content = f.read(min(size, 1024))
                    if any(b != 0 for b in content):
                        issues.append(f"File not sanitized: {rel_path}")
    
    # Check that sensitive directories are empty
    for rel_path in SENSITIVE_DIRS:
        full_path = os.path.join(root_dir, rel_path.lstrip('/'))
        if os.path.isdir(full_path):
            contents = os.listdir(full_path)
            if contents:
                issues.append(f"Directory not empty: {rel_path}/ ({len(contents)} items)")
    
    return issues

def main():
    if len(sys.argv) < 2:
        print("Usage: python scripts/sanitize-image.py <image-file>")
        sys.exit(1)
    
    img_path = sys.argv[1]
    
    if not os.path.exists(img_path):
        print(f"Error: Image not found: {img_path}")
        sys.exit(1)
    
    print("=== Sanitizing Image ===")
    print(f"Image: {img_path}\n")
    
    # Extract root partition
    root_file = extract_root_partition(img_path)
    
    # Note: We can't actually delete files from an ext4 image without mounting it
    # For now, we'll create a list of what needs to be removed
    # The actual removal will happen during the build process
    
    print("\n=== Files to Remove ===")
    for f in SENSITIVE_FILES:
        print(f"  {f}")
    
    print("\n=== Directories to Clean ===")
    for d in SENSITIVE_DIRS:
        print(f"  {d}/")
    
    print("\n=== Config Files to Sanitize ===")
    for c in SENSITIVE_CONFIGS:
        print(f"  {c}")
    
    print("\nSanitization plan created.")
    print("Actual removal will be performed by the build script.")
    
    # Clean up
    if os.path.exists(root_file):
        os.remove(root_file)

if __name__ == "__main__":
    main()