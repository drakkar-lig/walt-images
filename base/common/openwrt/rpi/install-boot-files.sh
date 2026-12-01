#!/bin/sh
# Copy the boot files resulting from the openwrt build of a Raspberry Pi
# image (kernel, device trees, firmware files) to /root/rootfs/boot.
# The model directories (/boot/rpi-<model>/) referencing these files are
# provided by overlay rpi<32|64>-openwrt.
#
# usage: install-boot-files.sh <kernel-arch> <kernel-image-name>
# (to be run in the openwrt tree)
# e.g. "arm zImage" or "arm64 Image": the kernel image is copied as
# /boot/<kernel-image-name>.
set -e
karch="$1"
kernel_img="$2"
BOOT=/root/rootfs/boot

KDIR=$(realpath build_dir/target-*/linux-bcm27xx_*)
LINUX_DIR=$(ls -d $KDIR/linux-[0-9]*)
DTS_DIR=$LINUX_DIR/arch/$karch/boot/dts

mkdir -p $BOOT/overlays
cd $KDIR
cp $kernel_img COPYING.linux LICENCE.broadcom \
   bootcode.bin start.elf fixup.dat start4.elf fixup4.dat $BOOT/
# device trees of the various rpi models
# (with these dtbs, the kernel version is consistent with the
# kernel, contrary to the ones of the firmware repository)
find $DTS_DIR -name "bcm27*-rpi-*.dtb" -exec cp {} $BOOT/ \;
cp $DTS_DIR/overlays/*.dtbo $DTS_DIR/overlays/README $BOOT/overlays/
# u-boot always passes an initramfs to the kernel: we provide an empty one
# (see /boot/common-rpi/u-boot-scripts/fetch.sh and
# base/common/openwrt/rpi/kernel-config)
cd $(mktemp -d)
find . | cpio -o -H newc --quiet | gzip -9 > $BOOT/initramfs-empty
