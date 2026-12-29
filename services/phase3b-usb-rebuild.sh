#!/bin/sh
# phase3b-usb-rebuild.sh — REBUILD /dev/sda as a proper hybrid USB stick (Phase 10 prep):
#   part1: 200M vfat ESP with EFI/BOOT/BOOTX64.EFI (grub EFI), grub/grub.cfg, copies of
#          kernel+initramfs;   part2: ext4 root, data copied over.
#   fstab + /boot/grub/grub.cfg rewritten by NEW partition UUIDs.
#   syslinux reinstalled on MBR (BIOS) + grub EFI on ESP (UEFI) => hybrid.
# Runs INSIDE the installer VM with /dev/sda mounted nowhere. WIPES sda. Data is
# copied from the OLD sda, so run it ONCE against the built image, not twice.
set -e
SECT=512
DEV=/dev/sda
echo "== phase3b: snapshot old layout =="
OLD_ROOT_UUID=$(blkid -s UUID -o value ${DEV}2 2>/dev/null || true)
echo "old root uuid=$OLD_ROOT_UUID"
mkdir -p /p1old /p2old /esp-stash
# mount old part2 (root) and old part1 (boot) to copy data out to RAM (tmpfs /work)
mount -t ext4 ${DEV}2 /p2old
mount -t ext4 ${DEV}1 /p1old || true
mkdir -p /work && mount -t tmpfs -o size=1200M tmpfs /work || { umount /p2old; exit 1; }
cp -a /p2old/. /work/root/ 2>/dev/null || { mkdir -p /work/root && cp -a /p2old/. /work/root/; }
[ -d /p1old ] && { mkdir -p /work/boot; cp -a /p1old/. /work/boot/ || true; }
umount /p1old 2>/dev/null || true; umount /p2old
sync

echo "== phase3b: recreate partition table =="
# wipe and create: p1 = 1MB..201MB vfat ESP (type EF), p2 = 201MB..end ext4 (type 83)
for i in 1 2 3 4 5 6 7 8; do dd if=/dev/zero of=$DEV bs=512 count=1 seek=$((1024*1024/512*i)) conv=notrunc 2>/dev/null || true; done
dd if=/dev/zero of=$DEV bs=512 count=34 2>/dev/null || true
sfdisk -q $DEV <<'EOF'
label: mbr
start=2048, size=409600, type=c, bootable
start=411648, type=83
EOF

echo "== phase3b: create filesystems =="
mkfs.vfat -F 32 -n HOMEOS_ESP ${DEV}1 >/dev/null
mkfs.ext4 -q -L HOMEOS_ROOT ${DEV}2
NEW_ESP_UUID=$(blkid -s UUID -o value ${DEV}1)
NEW_ROOT_UUID=$(blkid -s UUID -o value ${DEV}2)
echo "new esp uuid=$NEW_ESP_UUID root uuid=$NEW_ROOT_UUID"

echo "== phase3b: populate root =="
mkdir -p /mnt/root && mount ${DEV}2 /mnt/root
cp -a /work/root/. /mnt/root/
# fstab: ESP at /boot/efi, root by new UUID
cat > /mnt/root/etc/fstab <<EOF
UUID=$NEW_ROOT_UUID  /      ext4  defaults        0 1
UUID=$NEW_ESP_UUID   /boot/efi  vfat  ro,noatime      0 2
/dev/sda1  /boot/efi  vfat  ro,noatime  0 2
/dev/sda2  /          ext4  defaults  0 1
EOF
# grub.cfg on the (BIOS) partition — keep /boot/grub/grub.cfg loading by UUID
mkdir -p /mnt/root/boot/grub
cat > /mnt/root/boot/grub/grub.cfg <<EOF
set timeout=3
set default=0
menuentry "Portable Home OS" {
  linux /boot/vmlinuz-virt root=UUID=$NEW_ROOT_UUID modules=sd-mod,usb-storage,ext4 quiet console=ttyS0,115200 console=tty0
  initrd /boot/initramfs-virt
}
EOF

echo "== phase3b: mount ESP and populate =="
mkdir -p /mnt/esp && mount ${DEV}1 /mnt/esp
mkdir -p /mnt/esp/EFI/BOOT /mnt/esp/grub
# grub EFI binary from the installed system (grub-mkimage output or dist package)
if [ -f /mnt/root/usr/lib/grub/x86_64-efi/selftest.mod ]; then
  GRUBEFI=$(ls /mnt/root/usr/share/grub/bootx64.efi 2>/dev/null || ls /mnt/root/usr/lib/grub/x86_64-efi/*.efi 2>/dev/null | head -1)
fi
# Alpine doesn't ship bootx64.efi prebuilt unless grub-efoi installed; fall back to shim-less grub-mkimage
cp -f "$GRUBEFI" /mnt/esp/EFI/BOOT/BOOTX64.EFI 2>/dev/null || {
  # build a grub EFI image on the fly
  grub-mkimage -O x86_64-efi -p '(,1)/grub' -o /mnt/esp/EFI/BOOT/BOOTX64.EFI \
    part_gpt part_mbr fat ext2 normal boot linux configfile echo search search_fs_uuid \
    search_label ls cp cat gfxterm gfxmenu efi_gop efi_uga png date malloc halt reboot \
    efi_netfs efnet efivarfs tsc serial dynconf acpi spkterminal
}
cp -f /mnt/root/boot/grub/grub.cfg /mnt/esp/grub/grub.cfg
# ESP also carries a copy of kernel+initrd so grub prefix (,1) works even if root paths move
cp -f /work/boot/vmlinuz-virt /mnt/esp/vmlinuz-virt 2>/dev/null || cp -f /mnt/root/boot/vmlinuz-virt /mnt/esp/vmlinuz-virt
cp -f /work/boot/initramfs-virt /mnt/esp/initramfs-virt 2>/dev/null || cp -f /mnt/root/boot/initramfs-virt /mnt/esp/initramfs-virt
cat > /mnt/esp/grub/grub-esp.cfg <<EOF
set timeout=3
set default=0
menuentry "Portable Home OS (UEFI)" {
  linux (,2)/boot/vmlinuz-virt root=UUID=$NEW_ROOT_UUID modules=sd-mod,usb-storage,ext4 quiet console=ttyS0,115200 console=tty0
  initrd (,2)/boot/initramfs-virt
}
EOF
cp /mnt/esp/grub/grub.cfg /mnt/esp/grub/grub.cfg.bak; cp /mnt/esp/grub/grub-esp.cfg /mnt/esp/grub/grub.cfg
sync
umount /mnt/esp; umount /mnt/root

echo "== phase3b: install bootloaders =="
mount ${DEV}2 /mnt/root; mount ${DEV}1 /mnt/root/boot/efi
# BIOS: syslinux on MBR using old config (already in /mnt/root/boot/syslinux or copied)
if [ -d /mnt/root/boot/syslinux ] && command -v syslinux >/dev/null 2>&1; then
  syslinux -i ${DEV}1 || true
fi
# BIOS+UEFI grub (hybrid): grub-install to MBR and to ESP
grub-install --target=i386-pc --directory=/mnt/root/usr/lib/grub/i386-pc \
  --boot-directory=/mnt/root/boot $DEV 2>/dev/null || echo "grub i386-pc skipped"
grub-install --target=x86_64-efi --efi-directory=/mnt/root/boot/efi \
  --directory=/mnt/root/usr/lib/grub/x86_64-efi --no-nvram 2>/dev/null || echo "grub x86_64-efi skipped"
# final grub.cfg on ESP must load (,2) root
cp /mnt/root/boot/grub/grub.cfg /mnt/root/boot/efi/grub/grub.cfg.both 2>/dev/null || true
cat > /mnt/root/boot/efi/grub/grub.cfg <<EOF
set timeout=3
set default=0
menuentry "Portable Home OS (UEFI)" {
  linux (,2)/boot/vmlinuz-virt root=UUID=$NEW_ROOT_UUID modules=sd-mod,usb-storage,ext4 quiet console=ttyS0,115200 console=tty0
  initrd (,2)/boot/initramfs-virt
}
EOF
sync; umount -R /mnt/root
echo "PHASE3B_DONE root=$NEW_ROOT_UUID esp=$NEW_ESP_UUID"
