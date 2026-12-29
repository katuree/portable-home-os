#!/bin/sh
# homeos-esp-repair.sh — run INSIDE a booted Alpine VM (BIOS chain).
# Rebuilds the ESP (/dev/sda1) contents properly so UEFI auto-boot works:
#   mkfs.vfat, EFI/BOOT/BOOTX64.EFI (grub EFI), grub/ with grub.cfg + modules,
#   boot/vmlinuz-virt + initramfs-virt copies. Then installs grub x86_64-efi
#   into the rootfs (/usr/lib/grub/x86_64-efi) if missing (needs network/apk).
# Does NOT touch /dev/sda2 (root) except to add grub modules + fstab line.
set -e
DEV=/dev/sda
[ -b "$DEV1" ] || DEV1=${DEV}1
[ -b "$DEV2" ] || DEV2=${DEV}2
echo "== esp-repair: old uuids =="
blkid $DEV1 || true
blkid $DEV2 || true

echo "== stage A: make sure grub x86_64-efi modules exist in rootfs =="
if [ ! -d /usr/lib/grub/x86_64-efi ]; then
  echo "need grub x86_64-efi modules; trying apk (requires network)"
  apk update >/dev/null 2>&1 || true
  apk add --no-network grub-efi xfsprogs dosfstools 2>/dev/null || \
  apk add grub-efi efitools dosfstools 2>/dev/null || \
  apk add grub-efi 2>/dev/null || echo "apk grub-efi FAILED (will use grub-mkimage if present)"
fi
command -v grub-mkimage >/dev/null || echo "WARN: no grub-mkimage"
command -v mkfs.vfat >/dev/null || apk add dosfstools 2>/dev/null || true

echo "== stage B: rebuild ESP =="
ROOT_UUID=$(blkid -s UUID -o value $DEV2)
mkdir -p /work
mountpoint -q /work || mount -t tmpfs -o size=600M tmpfs /work
# stash kernel+initrd from current /boot (rootfs) before touching sda1
cp -f /boot/vmlinuz-virt /work/ 2>/dev/null || cp -f $DEV2/../boot/* /work/ 2>/dev/null || true
mkdir -p /mnt/esp
umount $DEV1 2>/dev/null || true
mkfs.vfat -F 32 -n HOMEOS_ESP $DEV1 >/dev/null
mount $DEV1 /mnt/esp
mkdir -p /mnt/esp/EFI/BOOT /mnt/esp/grub /mnt/esp/boot
cp -f /work/vmlinuz-virt /mnt/esp/boot/ 2>/dev/null || true
cp -f /work/initramfs-virt /mnt/esp/boot/ 2>/dev/null || true
# grub EFI image with built-in prefix on ESP
if command -v grub-mkimage >/dev/null; then
  grub-mkimage -O x86_64-efi -p '(,1)/grub' -o /mnt/esp/EFI/BOOT/BOOTX64.EFI \
    part_gpt part_mbr fat ext2 normal boot linux search search_fs_uuid search_label \
    ls configfile echo halt reboot efi_gop serial tsc acpi date malloc \
    || echo "grub-mkimage failed"
fi
cp -f /mnt/esp/EFI/BOOT/BOOTX64.EFI /mnt/esp/EFI/ALPINE.EFI 2>/dev/null || true
cat > /mnt/esp/grub/grub.cfg <<EOF
set timeout=3
set default=0
menuentry "Portable Home OS (UEFI)" {
  linux (,2)/boot/vmlinuz-virt root=UUID=$ROOT_UUID modules=sd-mod,usb-storage,ext4 quiet console=ttyS0,115200 console=tty0
  initrd (,2)/boot/initramfs-virt
}
EOF
sync
echo "ESP_NEW_UUID=$(blkid -s UUID -o value $DEV1)"
echo "== ensure rootfstab has ESP mounted at /boot/efi =="
ESP_UUID=$(blkid -s UUID -o value $DEV1)
grep -q "$ESP_UUID" /etc/fstab || echo "UUID=$ESP_UUID /boot/efi vfat ro,noatime 0 2" >> /etc/fstab
echo "ESP_REPAIR_DONE root=$ROOT_UUID esp=$ESP_UUID"
