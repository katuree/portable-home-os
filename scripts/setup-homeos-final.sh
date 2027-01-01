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
    networkmanager-cli \
    iptables \
    tailscale \
    freerdp \
    linux-firmware \
    linux-lts \
    weston \
    weston-backend-drm \
    weston-shell-kiosk \
    mesa-dri-gallium \
    mesa-egl \
    libinput \
    eudev \
    eudev-openrc \
    seatd \
    dbus \
    font-dejavu \
    busybox-extras

# Verify Weston backend and shell modules exist
echo "[2/10] Verifying Weston modules..."
if [ ! -f /usr/lib/libweston-16/drm-backend.so ]; then
    echo "ERROR: /usr/lib/libweston-16/drm-backend.so is missing"
    exit 1
fi
if [ ! -f /usr/lib/weston/kiosk-shell.so ]; then
    echo "ERROR: /usr/lib/weston/kiosk-shell.so is missing"
    exit 1
fi
echo "Weston DRM backend and kiosk shell verified"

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

# Create homeos user (locked password, no NOPASSWD)
echo "[5/10] Creating homeos user..."
adduser -D homeos
# Lock the password (no login allowed) - ignore if already locked
passwd -l homeos 2>/dev/null || true
addgroup homeos wheel
# Only allow specific commands the dashboard needs
cat > /etc/sudoers.d/homeos << 'EOF'
# HomeOS dashboard user - limited sudo access
homeos ALL=(ALL) NOPASSWD: /usr/bin/tailscale up, /usr/bin/tailscale down, /usr/bin/tailscale status
homeos ALL=(ALL) NOPASSWD: /usr/bin/systemctl restart homeos-*, /usr/bin/systemctl stop homeos-*
homeos ALL=(ALL) NOPASSWD: /usr/bin/nmcli device *, /usr/bin/nmcli connection *
homeos ALL=(ALL) NOPASSWD: /usr/sbin/wakeonlan *
EOF
chmod 0440 /etc/sudoers.d/homeos

# Configure services
echo "[6/10] Configuring services..."
rc-update add networkmanager default 2>/dev/null || true
rc-update add dbus default
rc-update add seatd default
rc-update add udev sysinit
rc-update add udev-trigger sysinit
rc-update add udev-settle sysinit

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

# Install service scripts - FAIL if any file is missing
echo "Installing service scripts..."
for f in homeos-ui.sh homeos-autologin.sh homeos-statusd.sh homeos-control.cgi \
         homeos-ui.openrc homeos-statusd.openrc homeos-mount.sh homeos-init.sh \
         homeos-wol.sh homeos-init.openrc; do
    if [ ! -f "/mnt/services/$f" ]; then
        echo "ERROR: Missing required service file: /mnt/services/$f"
        exit 1
    fi
done

install -m 0755 /mnt/services/homeos-ui.sh /usr/bin/homeos-ui
install -m 0755 /mnt/services/homeos-autologin.sh /sbin/homeos-autologin
install -m 0755 /mnt/services/homeos-statusd.sh /usr/bin/homeos-statusd
install -m 0755 /mnt/services/homeos-control.cgi /usr/libexec/homeos-ui/homeos-control.cgi
install -m 0755 /mnt/services/homeos-mount.sh /usr/bin/homeos-mount
install -m 0755 /mnt/services/homeos-init.sh /usr/bin/homeos-init
install -m 0755 /mnt/services/homeos-wol.sh /usr/bin/homeos-wol

install -m 0755 /mnt/services/homeos-ui.openrc /etc/init.d/homeos-ui
install -m 0755 /mnt/services/homeos-statusd.openrc /etc/init.d/homeos-statusd
install -m 0755 /mnt/services/homeos-init.openrc /etc/init.d/homeos-init

# Create tailscaled service file (binary is at /usr/sbin/tailscaled, not /usr/bin/tailscaled)
cat > /etc/init.d/tailscaled << 'EOF'
#!/sbin/openrc-run
description="Tailscale daemon"
command="/usr/sbin/tailscaled"
command_args="--state=/var/lib/tailscale/tailscaled.state"
command_background=true
pidfile="/run/tailscaled.pid"
depend() {
 need net
 after networking
}
EOF
chmod 0755 /etc/init.d/tailscaled

# Install UI files - FAIL if missing
echo "Installing UI files..."
for f in homeos-dashboard.html background.svg; do
    if [ ! -f "/mnt/ui/$f" ]; then
        echo "ERROR: Missing required UI file: /mnt/ui/$f"
        exit 1
    fi
done

install -m 0644 /mnt/ui/homeos-dashboard.html /usr/share/homeos-ui/
install -m 0644 /mnt/ui/background.svg /usr/share/homeos-ui/

if [ ! -f "/mnt/config/weston.ini" ]; then
    echo "ERROR: Missing required config file: /mnt/config/weston.ini"
    exit 1
fi
install -m 0644 /mnt/config/weston.ini /etc/weston/

# Enable HomeOS services
rc-update add homeos-ui default
rc-update add homeos-statusd default
rc-update add homeos-init default
rc-update add tailscaled default

# Configure autologin for tty1
if [ -f /etc/inittab ]; then
    sed -i 's#^tty1::respawn:/sbin/getty .*#tty1::respawn:/sbin/getty -L 38400 tty1 vt100 -n -l /sbin/homeos-autologin#' /etc/inittab
fi

# Create fstab
echo "[9/10] Creating fstab..."
cat > /etc/fstab << 'EOF'
# /etc/fstab: static file system information
devtmpfs  /dev  devtmpfs  defaults  0  0
/dev/root    /               ext4    defaults        1  1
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

# Get ESP UUID (where kernel and initramfs are located)
# During chroot, we need to get the UUID from the device, not the mount point
ESP_DEV=$(mount | grep 'on /boot ' | awk '{print $1}' | head -1)
if [ -z "$ESP_DEV" ]; then
    echo "ERROR: Could not find ESP device mounted at /boot"
    echo "Mount table:"
    mount | head -20
    exit 1
fi
# Extract UUID using sed (BusyBox-compatible)
ESP_UUID=$(blkid "$ESP_DEV" 2>/dev/null | sed -n 's/.*UUID="\([^"]*\)".*/\1/p' || echo "")
if [ -z "$ESP_UUID" ]; then
    echo "ERROR: Could not determine ESP UUID from device $ESP_DEV"
    echo "blkid output:"
    blkid "$ESP_DEV" 2>/dev/null || echo "blkid failed"
    exit 1
fi
echo "ESP device: $ESP_DEV"
echo "ESP UUID: $ESP_UUID"

# Get root filesystem UUID
ROOT_DEV=$(mount | grep 'on / ' | awk '{print $1}' | head -1)
if [ -z "$ROOT_DEV" ]; then
    echo "ERROR: Could not find root device"
    exit 1
fi
# Extract UUID using sed
ROOT_UUID=$(blkid "$ROOT_DEV" 2>/dev/null | sed -n 's/.*UUID="\([^"]*\)".*/\1/p' || echo "")
if [ -z "$ROOT_UUID" ]; then
    echo "ERROR: Could not determine root UUID from device $ROOT_DEV"
    echo "blkid output:"
    blkid "$ROOT_DEV" 2>/dev/null || echo "blkid failed"
    exit 1
fi
echo "Root device: $ROOT_DEV"
echo "Root UUID: $ROOT_UUID"

# Create GRUB configuration
mkdir -p /boot/grub
cat > /boot/grub/grub.cfg << EOF
set timeout=3
set default=0

menuentry "HomeOS" {
    load_video
    insmod part_gpt
    insmod fat
    insmod ext2
    # Search for ESP by UUID (where kernel and initramfs are)
    search --no-floppy --fs-uuid --set=root $ESP_UUID
    # Load kernel and initramfs from ESP root
    linux /vmlinuz-lts root=UUID=$ROOT_UUID rw console=tty0 console=ttyS0,115200 modules=sd-mod,usb-storage,ext4
    initrd /initramfs-lts
}
EOF

echo "GRUB installed and configured"

# Ensure initramfs includes required features
echo "[12/12] Configuring initramfs..."
# Set mkinitfs features to include base, ext4, scsi, usb, keyboard AND virtio
cat > /etc/mkinitfs/mkinitfs.conf << 'EOF'
features="base ext4 scsi usb keyboard virtio"
EOF

# Regenerate initramfs with new features
KVER=$(ls /lib/modules/ | head -1)
mkinitfs -F "base ext4 scsi usb keyboard virtio" "$KVER"

echo "Initramfs regenerated for kernel $KVER"
echo "=== HomeOS final setup complete ==="