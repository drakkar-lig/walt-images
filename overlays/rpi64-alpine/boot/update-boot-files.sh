#!/bin/sh
# rpi64-alpine: the firmware boots the kernel and initramfs directly
# (see common-rpi/config.txt). This script generates the FAT images
# downloaded by Raspberry Pi 5 VPN nodes (HTTP boot, see
# /boot/common-rpi/IMPORTANT.md), and checks the boot files.
#
# Run it after modifying the boot files (e.g. /boot/common-rpi/cmdline*.txt
# or config.txt), or after a kernel upgrade.
set -e
. /boot/update-boot-files-functions.sh

# Generate /boot/rpi-5-b/boot-[nfs|nbfs].img, used for HTTP boot (VPN)
# --------------------------------------------------------------------
cd /boot/rpi-5-b/
# note: keep nfs as last protocol of the loop: the image boots with nfs
# by default (when the server supports the nbfs version of the image, it
# runs /usr/bin/activate-nbfs.sh at image mount time, see
# /etc/walt/image.spec, which selects nbfs).
for proto in nbfs nfs
do
    ln -sf cmdline-${proto}.txt /boot/common-rpi/cmdline.txt
    # see /usr/share/walt-vpn/update-boot-img.sh (overlay rpi5-vpn)
    /usr/share/walt-vpn/update-boot-img.sh boot-${proto}.img
done
ln -sf boot-nfs.img boot.img

# Check boot files (no broken symlinks)
# -------------------------------------
check_boot_files
