#!/bin/sh
# setup-homeos-complete.sh - Complete HomeOS setup in chroot
# Installs all packages, services, dashboard, and creates user

set -e

# Ensure PATH includes sbin
export PATH="/sbin:/usr/sbin:$PATH"

echo "=== Setting up complete HomeOS in chroot ==="

# Update package repository
echo "[1/8] Updating package repository..."
apk update

# Install base packages
echo "[2/8] Installing base packages..."
apk add --no-cache \
    bash \
    curl \
    wget \
    git \
    openssh \
    openssh-client \
    openssh-server \
    sudo \
    networkmanager \
    iptables \
    tailscale \
    freerdp \
    linux-firmware \
    linux-lts \
    weston \
    mesa-dri-gallium \
    mesa-egl \
    libinput \
    eudev \
    eudev-openrc \
    seatd \
    dbus \
    font-dejavu \
    busybox-extras

# Install Chromium as Cog fallback
echo "[3/8] Installing browser (Cog or Chromium)..."
if ! apk add --no-cache cog 2>/dev/null; then
    echo "  Cog not available, installing Chromium..."
    apk add --no-cache chromium
fi

# Create homeos user
echo "[4/8] Creating homeos user..."
adduser -D homeos
echo "homeos:homeos" | chpasswd
addgroup homeos wheel
echo "homeos ALL=(ALL) NOPASSWD:ALL" >> /etc/sudoers

# Configure services
echo "[5/8] Configuring services..."
rc-update add networkmanager default 2>/dev/null || rc-update add NetworkManager default 2>/dev/null || echo "  NetworkManager service not found"
rc-update add sshd default
rc-update add tailscale default
rc-update add dbus default
rc-update add seatd default
rc-update add udev sysinit

# Set hostname
echo "homeos" > /etc/hostname

# Set timezone
echo "Asia/Kolkata" > /etc/timezone

# Configure network
echo "[6/8] Configuring network..."
cat > /etc/network/interfaces << 'EOF'
auto lo
iface lo inet loopback

auto eth0
iface eth0 inet dhcp
EOF

# Set up SSH to generate keys on first boot
echo "[7/8] Configuring SSH..."
mkdir -p /etc/ssh
ssh-keygen -A
# Clean up SSH host keys (will be regenerated on first boot)
rm -f /etc/ssh/ssh_host_*

# Create fstab
echo "[8/8] Creating fstab..."
cat > /etc/fstab << 'EOF'
# /etc/fstab: static file system information
/dev/root    /               ext4    defaults        1 1
EOF

# Create homeos directories
mkdir -p /usr/share/homeos-ui
mkdir -p /usr/libexec/homeos-ui
mkdir -p /etc/weston
mkdir -p /etc/homeos

echo "=== HomeOS complete setup finished ==="