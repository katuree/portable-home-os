#!/bin/sh
# setup-homeos.sh - Setup script for HomeOS image (runs in chroot)
# This script installs packages, configures services, and sets up the system

set -e

# Ensure apk is in PATH
export PATH="/sbin:/usr/sbin:$PATH"

echo "=== Setting up HomeOS in chroot ==="

# Update package repository
echo "Updating package repository..."
apk update

# Install essential packages
echo "Installing essential packages..."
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
    xorg-server \
    xf86-video-fbdev \
    xf86-input-libinput \
    mesa-dri-drivers \
    mesa-gl \
    lightdm \
    xfce4 \
    thunar \
    mousepad \
    firefox-esr

# Install firmware for hardware support
echo "Installing firmware..."
apk add --no-cache \
    linux-firmware-amd \
    linux-firmware-intel \
    linux-firmware-realtek \
    linux-firmware-atheros \
    linux-firmware-brcm \
    linux-firmware-i915 \
    linux-firmware-whence

# Configure services
echo "Configuring services..."
rc-update add NetworkManager default
rc-update add sshd default
rc-update add lightdm default

# Enable tailscale (will be configured at first boot)
rc-update add tailscale default

# Create homeos user
echo "Creating homeos user..."
adduser -D homeos
echo "homeos:homeos" | chpasswd
addgroup homeos wheel
echo "homeos ALL=(ALL) NOPASSWD:ALL" >> /etc/sudoers

# Configure network
echo "Configuring network..."
cat > /etc/network/interfaces << 'EOF'
auto lo
iface lo inet loopback

auto eth0
iface eth0 inet dhcp
EOF

# Set up SSH to generate keys on first boot
echo "Configuring SSH..."
mkdir -p /etc/ssh
ssh-keygen -A

# Clean up SSH host keys (will be regenerated on first boot)
rm -f /etc/ssh/ssh_host_*

# Set hostname
echo "homeos" > /etc/hostname

# Configure timezone
echo "Asia/Kolkata" > /etc/timezone

# Set up fstab
echo "Setting up fstab..."
cat > /etc/fstab << 'EOF'
# /etc/fstab: static file system information
/dev/root    /               ext4    defaults        1 1
/dev/sda2    none            swap    sw              0 0
EOF

# Create init script for HomeOS
echo "Creating HomeOS init script..."
cat > /etc/init.d/homeos << 'EOF'
#!/sbin/openrc-run
# HomeOS init script

depend() {
    need localmount net
    after bootmisc modules
}

start() {
    einfo "Starting HomeOS..."
    
    # Mount config partition if available
    /usr/bin/homeos-mount || {
        ewarn "HomeOS: Config partition not found"
    }
    
    return 0
}

stop() {
    einfo "Stopping HomeOS..."
    return 0
}
EOF

chmod +x /etc/init.d/homeos
rc-update add homeos default

# Create boot scripts directory
echo "Creating boot scripts..."
mkdir -p /usr/bin
mkdir -p /etc/homeos

echo "=== HomeOS setup complete ==="