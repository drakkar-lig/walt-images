#!/bin/sh
# vim:ts=2:sw=2:et

set -e

. /boot/update-boot-files-functions.sh

# Generate /boot/rpi-5-b/boot-[nfs|nbfs].img, used for HTTP boot (VPN)
# --------------------------------------------------------------------
cd /boot/rpi-5-b/
# note: keep nfs as last protocol of the loop (it will be the default)
for proto in nbfs nfs
do
    ln -sf cmdline-${proto}.txt /boot/common-rpi/cmdline.txt
    if outdated boot-${proto}.img $(ls -I "boot*.img")
    then
        # see /usr/share/walt-vpn/update-boot-img.sh (overlay rpi5-vpn)
        /usr/share/walt-vpn/update-boot-img.sh boot-${proto}.img
    fi
done
# the image boots with nfs by default: when the server supports the nbfs
# version of the image, it runs /usr/bin/activate-nbfs.sh at image mount
# time (see /etc/walt/image.spec), which selects nbfs.
ln -sf boot-nfs.img boot.img

# Check boot files (no broken symlinks)
# -------------------------------------
check_boot_files
