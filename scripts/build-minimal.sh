#!/bin/bash
# build-minimal.sh - Build image using existing tools

set -e

echo "=== Building HomeOS Image (Minimal) ==="

# Check if we have an existing image
if [ -f /tmp/homeos-final.img ]; then
    echo "Using existing image: /tmp/homeos-final.img"
    exit 0
fi

# Try to find alpine-make-vm-image
if [ -f /tmp/alpine-make-vm-image ]; then
    echo "Using /tmp/alpine-make-vm-image"
elif [ -f /tmp/alpine-make-vm-image/alpine-make-vm-image ]; then
    echo "Using /tmp/alpine-make-vm-image/alpine-make-vm-image"
    cd /tmp/alpine-make-vm-image
else
    echo "ERROR: alpine-make-vm-image not found"
    echo "Please clone it first: git clone https://gitlab.alpinelinux.org/alpine/alpine-make-vm-image.git /tmp/alpine-make-vm-image"
    exit 1
fi

# Build the image
echo "Building image..."
./alpine-make-vm-image \
    --image-format raw \
    --image-size 8G \
    --boot-mode UEFI \
    --kernel-flavor lts \
    --branch v3.25 \
    --script-chroot \
    /tmp/homeos-final.img \
    /tmp/homeos-build/setup-homeos-final.sh

echo "=== Build Complete ==="
ls -lh /tmp/homeos-final.img