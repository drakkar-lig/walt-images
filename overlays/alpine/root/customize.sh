#!/bin/sh

PACKAGES="alpine-base openrc nfs-utils openssh-server \
    netcat-openbsd lldpd vim linux-firmware htop udev \
    e2fsprogs"

image_kind="$1"

# images which support Raspberry Pi 5 VPN nodes (overlay rpi5-vpn)
if [ -e /usr/share/walt-vpn/tap-wrap.c ]
then
    vpn_capable_image=1
else
    vpn_capable_image=0
fi
# rpi-eeprom tools and bootloader EEPROM image of the Pi 5, for the WalT
# VPN enrollment (not packaged by alpine)
RPI_EEPROM_VERSION="v2026.10.30-2712"
RPI_EEPROM_URL="https://github.com/raspberrypi/rpi-eeprom/archive/refs/tags/${RPI_EEPROM_VERSION}.tar.gz"

# kexec feature is not activated in alpine kernels
# set to 1 if we recompile a kernel with kexec
HAS_KEXEC=0

ln -s /usr/sbin/mount.nbfs /sbin/mount.nbfs

case "$image_kind" in
    "rpi32")
        # armv7 image for models 2B, 3B and 3B+, booted through u-boot
        PACKAGES="linux-rpi u-boot-tools dtc \
                  raspberrypi-bootloader \
                  raspberrypi-utils $PACKAGES"
        ;;
    "rpi64")
        # aarch64 image for models 3B+, 4B and 5B, booted directly
        # by the firmware
        PACKAGES="linux-rpi dtc \
                  raspberrypi-bootloader \
                  raspberrypi-utils $PACKAGES"
        ;;
    "pc-x86-32"|"pc-x86-64")
        PACKAGES="linux-lts $PACKAGES"
        ;;
esac

if [ "$HAS_KEXEC" != 0 ]
then
    # (kexec-tools is in the community repository of the Alpine release)
    PACKAGES="$PACKAGES kexec-tools"
fi

if [ "$vpn_capable_image" = 1 ]
then
    # VPN tunnel (initramfs), VPN enrollment (keygen, curl, rpi-eeprom
    # tools, flashrom), generation of /boot/rpi-5-b/boot.img
    # VPN over Wi-Fi (initramfs): wpa_supplicant, and wireless-regdb
    # (without regulatory.db, cfg80211 retries calling the obsolete crda
    # helper for about 30s, and the init of the initramfs waits for the
    # end of these events)
    PACKAGES="$PACKAGES openssh-client openssh-keygen curl python3 \
              py3-pycryptodomex flashrom mtools dosfstools wpa_supplicant \
              wireless-regdb"
fi

# Install packages
apk add $PACKAGES

if [ "$vpn_capable_image" = 1 ]
then
    # compile tap-wrap
    # (note: this script does not stop on errors, thus the explicit checks)
    apk add --virtual .walt-build gcc musl-dev linux-headers
    if ! gcc -O2 -o /usr/bin/tap-wrap /usr/share/walt-vpn/tap-wrap.c
    then
        echo "compiling tap-wrap failed" >&2
        exit 1
    fi
    apk del .walt-build
    # rpi-eeprom tools, and the most recent EEPROM image of the "default"
    # release of the Pi 5 (that's what "rpi-eeprom-update -l" returns)
    cd /tmp
    if ! wget -q -O rpi-eeprom.tar.gz "$RPI_EEPROM_URL" || \
       ! tar xfz rpi-eeprom.tar.gz
    then
        echo "downloading rpi-eeprom failed" >&2
        exit 1
    fi
    cd rpi-eeprom-*
    install -m 755 rpi-eeprom-config rpi-eeprom-digest rpi-eeprom-update \
        /usr/bin/
    fw_dir=/usr/lib/firmware/raspberrypi/bootloader-2712/default
    mkdir -p $fw_dir
    cp $(ls firmware-2712/default/pieeprom-*.bin | sort | tail -n 1) \
       firmware-2712/default/recovery.bin $fw_dir/
    echo 'FIRMWARE_RELEASE_STATUS="default"' > /etc/default/rpi-eeprom-update
    cd /
    rm -rf /tmp/rpi-eeprom*
    # VPN client in the initramfs (see /sbin/mount.walt).
    # mkinitfs only includes the firmware files the modules declare (it
    # removes the others from /lib/firmware): copy the files specific to
    # the Wi-Fi chip of the Raspberry Pi 5 to another directory, which the
    # kernel parameter firmware_class.path adds to the firmware search
    # path (see /boot/common-rpi/cmdline-*.txt of overlay rpi64-alpine).
    fw=/usr/share/walt-vpn/firmware
    mkdir -p $fw/brcm
    cp -L /lib/firmware/brcm/brcmfmac43455-sdio.txt.zst \
          /lib/firmware/brcm/brcmfmac43455-sdio.raspberrypi,5-model-b.* \
          $fw/brcm/
    cat > /etc/mkinitfs/features.d/walt-vpn.files << EOF
/usr/bin/ssh
/usr/bin/ssh-agent
/usr/bin/ssh-add
/usr/bin/tap-wrap
/usr/share/walt-vpn/initramfs/walt-vpn-client
/usr/share/walt-vpn/initramfs/walt-vpn-tools
/usr/share/walt-vpn/initramfs/walt-vpn-os
/usr/share/walt-vpn/initramfs/walt-vpn-udhcpc.script
/sbin/wpa_supplicant
/usr/share/walt-vpn/firmware
EOF
    cat > /etc/mkinitfs/features.d/walt-vpn.modules << EOF
kernel/drivers/net/tun.ko*
kernel/drivers/nvmem/nvmem-rmem.ko*
kernel/drivers/mmc/core/mmc_block.ko*
kernel/drivers/mmc/host/sdhci*.ko*
kernel/fs/fat/*
kernel/fs/nls/nls_cp437.ko*
kernel/fs/nls/nls_iso8859-1.ko*
kernel/drivers/net/wireless/broadcom/brcm80211/*
kernel/net/wireless/cfg80211.ko*
EOF
    WALT_VPN_FEATURE="walt-vpn"
    # /bin/walt-vpn-auto-enroll: WalT servers >= v11 override it there
    mv /usr/bin/walt-vpn-auto-enroll /bin/
    rc-update add walt-vpn-auto-enroll default
    rc-update add walt-sshd-listen-address default  # sshd on walt-net only
fi

# enable services startup
rc-update add bootmisc sysinit
rc-update add devfs sysinit
rc-update add sysfs sysinit
rc-update add networking sysinit
rc-update add hwdrivers sysinit
rc-update add udev sysinit

rc-update add localmount default
rc-update add sshd default
rc-update add lldpd default

# enable login on serial line
sed -i -e 's/^#ttyS0\(.*\)ttyS0\(.*\)$/console\1console\2/' /etc/inittab

# generate sshd host keys
# note: the walt server with overwrite the ECDSA keypair when the
# the image is mounted.
ssh-keygen -A

# TODO: Install walt python packages
# add overlay walt-node
# apk add py3-pip
# pip3 install /root/*.whl
# This command works but is not useful for now:
# - kexec feature is not activated in alpine kernels
# - we should call walt-node-setup then to activate
#   walt logs daemon, but the current code only handles systemd
#   services.

# Enable fast reboots using fake ipxe and kexec
if [ "$HAS_KEXEC" != 0 ]
then
    ln -s $(which walt-ipxe-kexec-reboot) /bin/walt-reboot
    ln -s $(which walt-ipxe-kexec-reboot) /bin/walt-network-reboot
    ln -s $(which walt-ipxe-kexec-reboot) /bin/walt-hybrid-reboot
fi

# update initramfs with ability to use nfs & nbfs
echo 'kernel/fs/nfs/*' > /etc/mkinitfs/features.d/walt.modules
echo 'kernel/fs/fuse/*' >> /etc/mkinitfs/features.d/walt.modules
echo '/sbin/mount.nfs' > /etc/mkinitfs/features.d/walt.files
# note: since mkinitfs 3.14 (alpine 3.24), the initramfs is usr-merged
# (sbin -> usr/sbin), and mkinitfs fails to copy our symlink
# /sbin/mount.nbfs -> /usr/sbin/mount.nbfs; it then silently generates
# an incomplete initramfs. So we specify the target file.
echo '/usr/sbin/mount.nbfs' >> /etc/mkinitfs/features.d/walt.files
echo '/sbin/mount.walt' >> /etc/mkinitfs/features.d/walt.files
echo "features=\"base keymap kms virtio network dhcp walt $WALT_VPN_FEATURE\"" \
    > /etc/mkinitfs/mkinitfs.conf
for kversion in $(ls /lib/modules)
do
    if ! mkinitfs $kversion
    then
        echo "mkinitfs failed for kernel $kversion" >&2
        exit 1
    fi
done
chmod a+r /boot/initramfs-*     # for TFTP access

# generate boot files in relevant dirs
if [ -e /boot/update-boot-files.sh ]
then
    if ! /boot/update-boot-files.sh
    then
        echo "/boot/update-boot-files.sh failed" >&2
        exit 1
    fi
fi

# Allow passwordless root login on the serial console,
# unless the image can be used on a VPN node (its EEPROM holds its VPN
# credentials)
if [ "$vpn_capable_image" = 0 ]
then
    sed -i -e 's#^root:[^:]*:#root::#' /etc/shadow
fi

# cleanup
rm -rf /root/*
