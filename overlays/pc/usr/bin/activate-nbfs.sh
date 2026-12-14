#!/bin/busybox sh

# activate: replace target of symlinks
# (the walt server may run this script with a PATH without /bin, where
# alpine keeps the busybox applets such as ln)
export PATH="/usr/sbin:/usr/bin:/sbin:/bin"
cd /boot/common-ipxe/
ln -sf start-generic-nbfs.ipxe start-generic.ipxe
