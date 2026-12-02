#!/bin/sh

set -e

DEBUG=0  # set to 1 for easier debugging

if [ "$DEBUG" = 1 ]
then
    # indicate an error but exit sucessfully to let the
    # calling Dockerfile save this state.
    trap "echo ****** FIXME!!!!!!!!!!!! >&2; exit 0" EXIT
fi

PACKAGES="init ssh openssh-server usbutils \
    locales netcat-openbsd lldpd vim python3-pip python3-venv kexec-tools wget \
    htop e2fsprogs dosfstools iputils-ping python3-serial ntpsec-ntpdate \
    ifupdown lockfile-progs ptpd initramfs-tools nfs-common \
    jq"
PACKAGES_RPI5_VPN="mtools curl"    # for VPN enrollment, boot.img
PACKAGES_NO_RECOMMENDS="cron"

PACKAGES_FIRMWARE="firmware-realtek firmware-bnx2 firmware-bnx2x firmware-qlogic \
    firmware-atheros firmware-brcm80211 firmware-misc-nonfree"
EXTRACT_IKCONFIG_URL="https://raw.githubusercontent.com/torvalds/linux/v6.12/scripts/extract-ikconfig"

install_packages() {
    apt-get update
    DEBIAN_FRONTEND=noninteractive apt-get install -y "$@"
}

image_kind="$1"
kernel_version="$2"

if [ -e "/usr/share/walt-vpn/tap-wrap.c" ]
then
    vpn_capable_image=1
else
    vpn_capable_image=0
fi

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

# nbfs kernel client: the images with the archive of its DKMS sources
# (overlay nbfs-dkms) extract it as /usr/src/nbfs-<version> and build it
# for each kernel; this tree and the headers metapackage let DKMS rebuild
# it for a kernel installed later. Their initramfs mounts the root with it
# instead of the fuse client (see hooks/walt), and they declare the nbfs
# feature of the servers supporting this client.
nbfs_archive="/root/nbfs-kernel-client.tar.gz"
if [ -e "$nbfs_archive" ]
then
    tar -xzf "$nbfs_archive" -C /usr/src --no-same-owner
    rm "$nbfs_archive"
    nbfs_src="$(ls -d /usr/src/nbfs-*)"
    case "$image_kind" in
        "pc-x86-64")
            nbfs_headers="linux-headers-amd64" ;;
        *)  # rpi64: headers already in $PACKAGES
            nbfs_headers="" ;;
    esac
    install_packages --no-install-recommends dkms $nbfs_headers
    for kversion in $(ls /lib/modules)
    do
        dkms install "nbfs/${nbfs_src#/usr/src/nbfs-}" -k "$kversion"
    done
    # DKMS signs the modules with a key it generates: remove it, since
    # all the nodes booting the image would share this private key
    rm -f /var/lib/dkms/mok.key /var/lib/dkms/mok.pub
    sed -i -E 's/"nbfs-[0-9]+"/"nbfs-251126"/' /etc/walt/image.spec
    grep -q '"nbfs-251126"' /etc/walt/image.spec
fi

# do this early (but we need wget) because it sometimes fails
# (e.g., "429 Too Many Requests" errors)
cd /tmp
wget --tries=5 --waitretry=30 --retry-on-http-error=429,503 $EXTRACT_IKCONFIG_URL

# if source is provided (for images which support WalT VPN),
# compile tap-wrap
if [ -e "/usr/share/walt-vpn/tap-wrap.c" ]
then
    gcc -O2 -o /usr/bin/tap-wrap /usr/share/walt-vpn/tap-wrap.c
fi

# copy the directory tree /late to /
cd /late
cp -r . /

# Install walt python packages
python3 -m venv /opt/walt-node
/opt/walt-node/bin/pip install --upgrade pip
/opt/walt-node/bin/pip install /root/*.whl
/opt/walt-node/bin/walt-node-setup

# Configure locale
echo 'en_US.UTF-8 UTF-8' >> /etc/locale.gen
echo 'fr_FR.UTF-8 UTF-8' >> /etc/locale.gen
locale-gen

# extract missing kernel config files (ik=in-kernel)
# and generate initramfs images
for kversion in $(ls /lib/modules)
do
    if [ ! -f "/boot/config-$kversion" ]
    then
        sh /tmp/extract-ikconfig \
            "/lib/modules/$kversion/kernel/kernel/configs.ko"*  \
            > "/boot/config-$kversion"
    fi
    update-initramfs -u -k $kversion
done
rm /tmp/extract-ikconfig

# generate boot files in relevant dirs
if [ -e /boot/update-boot-files.sh ]
then
    /boot/update-boot-files.sh
fi

if [ "$image_kind" = "rpi32" -o "$image_kind" = "rpi64" ]
then
    # let systemd use the watchdog with a 180s timeout
    sed -i -e 's/.*\(RuntimeWatchdogSec\).*/\1=180/g' \
           -e 's/.*\(RebootWatchdogSec\).*/\1=180/g' /etc/systemd/system.conf
fi

# Allow passwordless root login on the serial console,
# unless the image can be used on a VPN node
if [ "$vpn_capable_image" = 0 ]
then
    sed -i -e 's#^root:[^:]*:#root::#' /etc/shadow
fi

# Enable our custom systemd units
systemctl enable uptime-ready       # save uptime in /run when ready
systemctl enable walt-lldp-monitor  # notify LLDP neighbors to server
systemctl enable ptpd               # PTP client (see walt-ptpd)
if [ "$image_kind" = "rpi32" -o "$image_kind" = "rpi64" ]
then
    systemctl enable boot-firmware.mount           # RPi OS requirement
fi
if [ "$image_kind" = "rpi64" ]
then
    systemctl enable walt-vpn-auto-enroll.service  # as the name suggests
    systemctl enable walt-sshd-listen-address.service  # sshd on walt-net only
fi

# tweak for faster bootup
systemctl disable systemd-timesyncd
systemctl disable apt-daily.timer
systemctl disable apt-daily-upgrade.timer
if [ "$image_kind" = "rpi32" -o "$image_kind" = "rpi64" ]
then
    systemctl disable rpi-eeprom-update
fi
for timer_unit in $(ls /etc/systemd/system/timers.target.wants)
do
    systemctl disable "$timer_unit"
done

# File policy-rc.d is available by default in debian images on docker hub
# to prevent apt to start services immediately after they are installed.
# Since in "walt image shell" we now start systemd, we can now restore
# this default behavior.
rm -f /usr/sbin/policy-rc.d

# cleanup
rm -f $WALT_APT_CONF
rm -rf /var/lib/apt/lists/*
rm -rf /var/cache/apt/*
rm -rf /root/*
# pip cache and wget HSTS file (HOME is /root, or / if /etc/passwd did not
# exist yet when the build step started)
rm -rf "${HOME:-/root}/.cache" "${HOME:-/root}/.wget-hsts"

if [ "$DEBUG" = 1 ]
then
    # remove the exit handler.
    trap "" EXIT
fi
