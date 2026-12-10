#!/bin/sh
# First part of the customization of the debian images: debootstrap's
# second stage (images built with debootstrap) and installation of the
# packages. It depends on the image kind only, not on the overlays: some
# Dockerfiles run it in a separate step before copying the overlays, so
# that this long step stays in the docker build cache when only overlays
# change (customize.sh then skips it). Otherwise, customize.sh runs it.
#
# usage: customize-packages.sh <image-kind>

set -e

PACKAGES="init ssh openssh-server usbutils \
    locales netcat-openbsd lldpd vim python3-pip python3-venv kexec-tools wget \
    htop e2fsprogs dosfstools iputils-ping python3-serial ntpsec-ntpdate \
    ifupdown lockfile-progs ptpd initramfs-tools nfs-common \
    jq"
# VPN enrollment, boot.img, Wi-Fi
PACKAGES_RPI5_VPN="mtools curl wpasupplicant wireless-regdb"
PACKAGES_NO_RECOMMENDS="cron"

PACKAGES_FIRMWARE="firmware-realtek firmware-bnx2 firmware-bnx2x firmware-qlogic \
    firmware-atheros firmware-brcm80211 firmware-misc-nonfree"

install_packages() {
    apt-get update
    DEBIAN_FRONTEND=noninteractive apt-get install -y "$@"
}

image_kind="$1"

if [ "$image_kind" = "rpi32" -o "$image_kind" = "rpi64" ]
then
    # resume deboostrap process
    mv /bin/mount /bin/mount.saved
    ln -sf /bin/true /bin/mount
    /debootstrap/debootstrap --second-stage
    mv /bin/mount.saved /bin/mount

    # apt sources are defined in /etc/apt/sources.list.d/*.sources
    # (see populate_rpi_rootfs.sh), remove the one written by debootstrap
    rm -f /etc/apt/sources.list
    mkdir -p /media/sdcard
elif [ "$image_kind" = "nanopi-r5c" ]
then
    /debootstrap/debootstrap --second-stage
fi

# The Dockerfiles may provide a docker build cache mount at
# /tmp/walt-apt-cache, for the downloaded packages and the package lists:
# it is not stored in the image layers, and it is kept for the next builds
# (no need to download the packages again). If so, configure apt to use it
# until the end of this script. (Not before debootstrap's second stage
# above: it installs the packages its first stage left in
# /var/cache/apt/archives.)
WALT_APT_CACHE=/tmp/walt-apt-cache
WALT_APT_CONF=/etc/apt/apt.conf.d/00walt-build-cache
if grep -q " $WALT_APT_CACHE " /proc/mounts
then
    mkdir -p $WALT_APT_CACHE/archives/partial $WALT_APT_CACHE/lists/partial
    chown _apt:root $WALT_APT_CACHE/archives/partial \
                    $WALT_APT_CACHE/lists/partial
    cat > $WALT_APT_CONF << EOF
Dir::Cache::archives "$WALT_APT_CACHE/archives/";
Dir::State::lists "$WALT_APT_CACHE/lists/";
APT::Keep-Downloaded-Packages "true";
EOF
fi

if [ -d /var/cache/apt/archives/partial ]
then
    chown _apt:root /var/cache/apt/archives/partial
    chmod 700 /var/cache/apt/archives/partial
fi

case "$image_kind" in
    "rpi32")
        PACKAGES="u-boot-tools raspi-utils raspi-firmware rpi-eeprom \
                  raspberrypi-archive-keyring \
                  linux-image-rpi-v6 linux-image-rpi-v7 \
                  linux-image-rpi-v8:arm64 \
                  $PACKAGES $PACKAGES_FIRMWARE"
        # rpi-4-b boots the 64-bit kernel (rpi-v8), since the
        # 32-bit one (rpi-v7) has no driver for its ethernet chip.
        dpkg --add-architecture arm64
        arch=arm
        ;;
    "rpi64")
        # all models boot the rpi-v8 kernel, including the rpi-5-b (the
        # rpi-2712 kernel uses 16K memory pages, unsupported by nbfs, see
        # base/common/rpi5-vpn/README.md in the walt-images repository)
        PACKAGES="u-boot-tools raspi-utils raspi-firmware rpi-eeprom \
                  raspberrypi-archive-keyring \
                  linux-image-rpi-v8 linux-headers-rpi-v8 \
                  $PACKAGES $PACKAGES_RPI5_VPN $PACKAGES_FIRMWARE"
        arch=arm64
        ;;
    "nanopi-r5c")
        # note: firmware added by Dockerfile
        PACKAGES="u-boot-tools linux-image-arm64 \
                  rfkill wireless-regdb wpasupplicant $PACKAGES"
        ;;
    "pc-x86-64")
        PACKAGES="linux-image-amd64 $PACKAGES $PACKAGES_FIRMWARE"
        ;;
esac

case "$image_kind" in
    "pc-x86-64")
        if [ -f /etc/apt/sources.list ]
        then
                # add non-free apt section
                sed -i -e 's/main/main non-free/g' /etc/apt/sources.list
        else
                # new source format, >= bookworm, add non-free-firmware section
                sed -i -e 's/main/main non-free-firmware/g' \
                            /etc/apt/sources.list.d/debian.sources
        fi
        ;;
esac

# Do not generate the initramfs when the kernel packages are installed:
# customize.sh generates it after the overlays are copied (they provide
# initramfs hooks), and a copy generated here would remain in the image
# layer of this step if it is a separate one. (The initramfs-tools trigger
# only updates existing initramfs files.)
export INITRD=No

# this file should be temporarily diverted for the package installation to pass
[ -e "/etc/default/lldpd" ] && mv /etc/default/lldpd /etc/default/lldpd.new

# Install packages
install_packages $PACKAGES
install_packages --no-install-recommends $PACKAGES_NO_RECOMMENDS

if [ "$image_kind" = "rpi32" -o "$image_kind" = "rpi64" ]
then
    # package raspberrypi-archive-keyring now manages the signing key
    # of archive.raspberrypi.com, remove our bootstrap copy
    rm /etc/apt/trusted.gpg.d/raspberrypi-archive-bootstrap.asc
fi

# restore diverted file
[ -e "/etc/default/lldpd.new" ] && mv /etc/default/lldpd.new /etc/default/lldpd

# Leave nothing big in the image layer of this step if it is a separate
# one: the package lists and downloaded packages (if apt does not use the
# docker build cache mount, see above), and the package cache files.
rm -rf /var/lib/apt/lists/*
rm -rf /var/cache/apt/*

# let customize.sh know this step was done
mkdir -p /var/lib/walt-build
touch /var/lib/walt-build/packages-installed
