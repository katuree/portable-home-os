#!/bin/sh
# setup-homeos-final.sh - Complete HomeOS setup with security hardening

set -e

# Ensure PATH includes sbin
export PATH="/sbin:/usr/sbin:$PATH"

echo "=== Setting up final HomeOS in chroot ==="

# Update package repository
echo "[1/10] Updating package repository..."
apk update

# Install base packages
echo "[2/10] Installing base packages..."
apk add --no-cache \
    bash \
    curl \
    wget \
    git \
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
echo "[3/10] Installing browser..."
if ! apk add --no-cache cog 2>/dev/null; then
    echo "  Cog not available, installing Chromium..."
    apk add --no-cache chromium
fi

# SECURITY: Remove SSH server (not needed per architecture)
echo "[4/10] Removing SSH server (security hardening)..."
apk del --no-cache openssh-server openssh-client-common openssh-sftp-server 2>/dev/null || true
rm -f /etc/ssh/ssh_host_* 2>/dev/null || true
rm -f /etc/init.d/sshd 2>/dev/null || true

# Create homeos user
echo "[5/10] Creating homeos user..."
adduser -D homeos
echo "homeos:homeos" | chpasswd
addgroup homeos wheel
echo "homeos ALL=(ALL) NOPASSWD:ALL" >> /etc/sudoers

# Configure services
echo "[6/10] Configuring services..."
rc-update add networkmanager default 2>/dev/null || true
rc-update add tailscale default
rc-update add dbus default
rc-update add seatd default
rc-update add udev sysinit

# Set hostname
echo "homeos" > /etc/hostname

# Set timezone
echo "Asia/Kolkata" > /etc/timezone

# Configure network
echo "[7/10] Configuring network..."
cat > /etc/network/interfaces << 'EOF'
auto lo
iface lo inet loopback

auto eth0
iface eth0 inet dhcp
EOF

# Install HomeOS scripts and dashboard
echo "[8/10] Installing HomeOS scripts and dashboard..."
mkdir -p /usr/bin
mkdir -p /usr/share/homeos-ui
mkdir -p /usr/libexec/homeos-ui
mkdir -p /etc/weston
mkdir -p /etc/homeos
mkdir -p /etc/init.d

# Install service scripts
if [ -f /mnt/services/homeos-ui.sh ]; then
    install -m 0755 /mnt/services/homeos-ui.sh /usr/bin/homeos-ui
fi
if [ -f /mnt/services/homeos-autologin.sh ]; then
    install -m 0755 /mnt/services/homeos-autologin.sh /sbin/homeos-autologin
fi
if [ -f /mnt/services/homeos-statusd.sh ]; then
    install -m 0755 /mnt/services/homeos-statusd.sh /usr/bin/homeos-statusd
fi
if [ -f /mnt/services/homeos-control.cgi ]; then
    install -m 0755 /mnt/services/homeos-control.cgi /usr/libexec/homeos-ui/homeos-control.cgi
fi
if [ -f /mnt/services/homeos-ui.openrc ]; then
    install -m 0755 /mnt/services/homeos-ui.openrc /etc/init.d/homeos-ui
fi
if [ -f /mnt/services/homeos-statusd.openrc ]; then
    install -m 0755 /mnt/services/homeos-statusd.openrc /etc/init.d/homeos-statusd
fi

# Install UI files
if [ -f /mnt/ui/homeos-dashboard.html ]; then
    install -m 0644 /mnt/ui/homeos-dashboard.html /usr/share/homeos-ui/
fi
if [ -f /mnt/ui/background.svg ]; then
    install -m 0644 /mnt/ui/background.svg /usr/share/homeos-ui/
fi
if [ -f /mnt/config/weston.ini ]; then
    install -m 0644 /mnt/config/weston.ini /etc/weston/
fi

# Enable HomeOS services
rc-update add homeos-ui default 2>/dev/null || true
rc-update add homeos-statusd default 2>/dev/null || true

# Configure autologin for tty1
if [ -f /etc/inittab ]; then
    sed -i 's#^tty1::respawn:/sbin/getty .*#tty1::respawn:/sbin/getty -L 38400 tty1 vt100 -n -l /sbin/homeos-autologin#' /etc/inittab
fi

# Create fstab
echo "[9/10] Creating fstab..."
cat > /etc/fstab << 'EOF'
# /etc/fstab: static file system information
/dev/root    /               ext4    defaults        1 1
EOF

# SECURITY: Clean up any baked-in secrets
echo "[10/12] Cleaning up secrets..."
rm -rf /var/lib/tailscale/* 2>/dev/null || true
rm -rf /root/.ssh/* 2>/dev/null || true
rm -f /etc/wpa_supplicant/wpa_supplicant.conf 2>/dev/null || true
rm -rf /etc/NetworkManager/system-connections/* 2>/dev/null || true

# Install GRUB bootloader
echo "[11/12] Installing GRUB bootloader..."
apk add --no-cache grub grub-efi

# Verify EFI modules are present
if [ ! -f /usr/lib/grub/x86_64-efi/modinfo.sh ]; then
    echo "ERROR: GRUB EFI modules not found at /usr/lib/grub/x86_64-efi/modinfo.sh"
    echo "Available grub files:"
    find /usr/lib/grub -name "modinfo.sh" 2>/dev/null || echo "No modinfo.sh found"
    exit 1
fi
echo "GRUB EFI modules verified"

# Find the ESP mount point (alpine-make-vm-image mounts it at /efi)
ESP_MOUNT="/efi"
ROOT_MOUNT="/"

# Install GRUB to ESP with removable media support
# Use --removable and --no-nvram to avoid NVRAM dependencies
# alpine-make-vm-image mounts the ESP at /boot (not /efi)
ESP_MOUNT="/boot"
ROOT_MOUNT="/"

echo "ESP mount point: $ESP_MOUNT"
echo "Root mount point: $ROOT_MOUNT"

# Create EFI/BOOT directory if it doesn't exist
mkdir -p "$ESP_MOUNT/EFI/BOOT"

# Install GRUB to ESP
grub-install \
    --target=x86_64-efi \
    --efi-directory="$ESP_MOUNT" \
    --boot-directory="$ROOT_MOUNT/boot" \
    --bootloader-id=GRUB \
    --removable \
    --no-nvram

# Verify BOOTX64.EFI exists
if [ ! -f "$ESP_MOUNT/EFI/BOOT/BOOTX64.EFI" ]; then
    echo "ERROR: BOOTX64.EFI not found at $ESP_MOUNT/EFI/BOOT/"
    echo "ESP contents:"
    ls -la "$ESP_MOUNT/EFI/BOOT/" 2>/dev/null || echo "EFI/BOOT directory not found"
    exit 1
fi
echo "BOOTX64.EFI verified"

# Get root filesystem UUID
ROOT_UUID=$(blkid -s UUID -o value $(mount | grep 'on / ' | awk '{print $1}') 2>/dev/null || echo "")
if [ -z "$ROOT_UUID" ]; then
    echo "Warning: Could not determine root UUID, using /dev/root"
    ROOT_DEVICE="/dev/root"
else
    ROOT_DEVICE="UUID=$ROOT_UUID"
    echo "Root UUID: $ROOT_UUID"
fi

# Create GRUB configuration
mkdir -p /boot/grub
cat > /boot/grub/grub.cfg << EOF
set timeout=3
set default=0

menuentry "HomeOS" {
    load_video
    insmod part_gpt
    insmod ext2
    search --no-floppy --fs-uuid --set=root $ROOT_UUID
    linux /boot/vmlinuz-lts root=$ROOT_DEVICE rw console=tty0 console=ttyS0,115200
    initrd /boot/initramfs-lts
}
EOF

echo "GRUB installed and configured"

# Ensure initramfs includes USB and ext4 support
echo "[12/12] Configuring initramfs..."
cat >> /etc/mkinitfs/features.d/usb.modules << 'EOF'
usb
usbhid
uhci-hcd
ehci-hcd
xhci-hcd
EOF

cat >> /etc/mkinitfs/features.d/filesystems.modules << 'EOF'
ext4
vfat
EOF

# Regenerate initramfs with new features
mkinitfs -F "base boot cryptroot keyboard" $(ls /lib/modules/)

echo "=== HomeOS final setup complete ==="