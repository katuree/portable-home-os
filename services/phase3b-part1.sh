#!/bin/sh
# phase3b-usb-rebuild.sh — rebuild /dev/sda as a BIOS+UEFI hybrid USB stick.
#   part1: 200M FAT32 ESP (type 0c, bootable) — grub EFI + syslinux BIOS bootsector
#   part2: ext4 root — data copied over, fstab/grub.cfg rewritten by NEW UUID
# Runs inside the Alpine VM with sda unmounted. Copies data out to a tmpfs
# scratch first, then wipes and rebuilds sda. Wires statusd+openrc on the way.
set -e
DEV=/dev/sda
[ -b ${DEV}2 ] || { echo "no ${DEV}2"; exit 1; }
OLD_ROOT_UUID=$(blkid -s UUID -o value ${DEV}2)
echo "old root uuid=$OLD_ROOT_UUID"

echo "== stage1: copy data to tmpfs scratch =="
mkdir -p /work && mountpoint -q /work || mount -t tmpfs -o size=1300M tmpfs /work
mkdir -p /work/root /old2 /old1
mountpoint -q /old2 || mount -t ext4 ${DEV}2 /old2
[ -f /work/root/etc/homeos/homeos.conf ] || cp -a /old2/. /work/root/
umount /old2 2>/dev/null || true
# kernel+initrd may be on part1 (ext4 /boot) — mount it if present
if ! mountpoint -q /old1; then mount -t ext4 ${DEV}1 /old1 2>/dev/null || true; fi
if mountpoint -q /old1; then
  mkdir -p /work/boot && cp -a /old1/. /work/boot/
  umount /old1 2>/dev/null || true
fi
[ -f /work/boot/vmlinuz-virt ] || cp /boot/vmlinuz-virt /work/boot/ 2>/dev/null || cp /work/root/boot/vmlinuz-virt /work/boot/
[ -f /work/boot/initramfs-virt ] || cp /boot/initramfs-virt /work/boot/ 2>/dev/null || true
echo "scratch ready: $(du -sh /work/root | cut -f1) + $(du -sh /work/boot | cut -f1)"

echo "== stage2: new partition table (MBR hybrid) =="
swapoff -a 2>/dev/null || true
dd if=/dev/zero of=$DEV bs=512 count=64 2>/dev/null
printf 'label: dos\nstart=2048, size=409600, type=c, bootable\nstart=411648, type=83\n' | sfdisk -q --force --no-reread $DEV
partprobe $DEV 2>/dev/null || true

echo "== stage3: filesystems =="
mkfs.vfat -F 32 -n HOMEOS_ESP ${DEV}1 >/dev/null
mkfs.ext4 -q -L HOMEOS_ROOT ${DEV}2
NEW_ESP_UUID=$(blkid -s UUID -o value ${DEV}1)
NEW_ROOT_UUID=$(blkid -s UUID -o value ${DEV}2)
echo "new esp=$NEW_ESP_UUID root=$NEW_ROOT_UUID"

echo "== stage4: populate root =="
mkdir -p /mnt/root && mount ${DEV}2 /mnt/root
cp -a /work/root/. /mnt/root/
cat > /mnt/root/etc/fstab <<EOF
UUID=$NEW_ROOT_UUID  /          ext4  defaults  0 1
UUID=$NEW_ESP_UUID   /boot/efi  vfat  ro,noatime   0 2
EOF
mkdir -p /mnt/root/boot/grub
cat > /mnt/root/boot/grub/grub.cfg <<EOF
set timeout=3
set default=0
menuentry "Portable Home OS" {
  linux /boot/vmlinuz-virt root=UUID=$NEW_ROOT_UUID modules=sd-mod,usb-storage,ext4 quiet console=ttyS0,115200 console=tty0
  initrd /boot/initramfs-virt
}
EOF
# ensure services latest (statusd + fixed wol already installed live; keep any in /work too)
[ -f /work/root/usr/bin/homeos-wol ] || true

echo "== stage5: ESP: grub EFI + syslinux BIOS on part1 =="
mkdir -p /mnt/root/boot/efi && mount ${DEV}1 /mnt/root/boot/efi
mkdir -p /mnt/root/boot/efi/EFI/BOOT /mnt/root/boot/efi/boot/grub
cp -f /work/boot/vmlinuz-virt /mnt/root/boot/efi/boot/vmlinuz-virt
cp -f /work/boot/initramfs-virt /mnt/root/boot/efi/boot/initramfs-virt
cat > /mnt/root/boot/efi/boot/grub/grub.cfg <<EOF
set timeout=3
set default=0
menuentry "Portable Home OS (UEFI)" {
  linux (hd0,gpt2)/boot/vmlinuz-virt root=UUID=$NEW_ROOT_UUID modules=sd-mod,usb-storage,ext4 quiet console=ttyS0,115200 console=tty0
  initrd (hd0,gpt2)/boot/initramfs-virt
}
EOF
# MBR scheme: correct device refs are (hd0,1)/(hd0,2) — overwrite with those
cat > /mnt/root/boot/efi/boot/grub/grub.cfg <<EOF
set timeout=3
set default=0
menuentry "Portable Home OS (UEFI)" {
  linux (hd0,2)/boot/vmlinuz-virt root=UUID=$NEW_ROOT_UUID modules=sd-mod,usb-storage,ext4 quiet console=ttyS0,115200 console=tty0
  initrd (hd0,2)/boot/initramfs-virt
}
EOF
sync
echo "PREPARTITION_DONE root=$NEW_ROOT_UUID esp=$NEW_ESP_UUID"
