#!/bin/sh

# activate nbfs (called by the walt server, see /etc/walt/image.spec):
# replace the targets of the cmdline.txt and boot.img symlinks
cd /boot/common-rpi/
ln -sf cmdline-nbfs.txt cmdline.txt
cd /boot/rpi-5-b/
ln -sf boot-nbfs.img boot.img
