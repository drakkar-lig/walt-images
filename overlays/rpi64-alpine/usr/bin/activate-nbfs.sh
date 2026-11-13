#!/bin/sh

# activate nbfs (called by the walt server, see /etc/walt/image.spec):
# replace the target of the cmdline.txt symlink
# (the walt server may run this script with a PATH without /bin, where
# alpine keeps the busybox applets such as ln)
export PATH="/usr/sbin:/usr/bin:/sbin:/bin"
cd /boot/common-rpi/
ln -sf cmdline-nbfs.txt cmdline.txt
