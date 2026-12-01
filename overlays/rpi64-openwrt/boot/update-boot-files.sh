#!/bin/sh
# Generate /boot/rpi-5-b/boot.img (HTTP boot of Raspberry Pi 5 VPN nodes,
# see /boot/common-rpi/IMPORTANT.md), and check the boot files.
#
# Run this script after modifying the boot files (e.g.,
# /boot/common-rpi/cmdline.txt or config.txt).
# (At image build time, WALT_VPN_DIR indicates where the scripts of
# /usr/share/walt-vpn are.)
set -e
WALT_VPN_DIR="${WALT_VPN_DIR:-/usr/share/walt-vpn}"

# Check boot files (no broken symlinks)
broken=0
for f in $(find /boot -type l)
do
    if [ ! -e "$f" ]
    then
        [ $broken = 1 ] || echo "Issue detected in /boot. Broken symlinks:"
        echo "$f"
        broken=1
    fi
done
[ $broken = 0 ] || exit 1

# Generate /boot/rpi-5-b/boot.img
cd /boot/rpi-5-b
"$WALT_VPN_DIR/update-boot-img.sh" boot.img
