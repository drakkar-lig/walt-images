#!/bin/sh

set -e

DEBUG=0  # set to 1 for easier debugging

if [ "$DEBUG" = 1 ]
then
    # indicate an error but exit sucessfully to let the
    # calling Dockerfile save this state.
    trap "echo ****** FIXME!!!!!!!!!!!! >&2; exit 0" EXIT
fi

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

# Debootstrap's second stage and installation of the packages: some
# Dockerfiles run this step separately, before copying the overlays (see
# customize-packages.sh).
if [ ! -e /var/lib/walt-build/packages-installed ]
then
    sh /root/customize-packages.sh "$image_kind"
fi
# (in this case, copying the overlays brought this file again)
rm -f /etc/apt/trusted.gpg.d/raspberrypi-archive-bootstrap.asc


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

# the kernel packages were installed without generating the initramfs
# (see customize-packages.sh), so they did not create the symlinks
# /initrd.img[.old] (used by the pc boot files): create them, pointing to
# the version of /vmlinuz[.old], as linux-update-symlinks does
for link in vmlinuz vmlinuz.old
do
    if [ -L "/$link" ]
    then
        kversion="$(readlink "/$link" | sed -e 's/.*vmlinuz-//')"
        initrd_link="/$(echo $link | sed -e 's/vmlinuz/initrd.img/')"
        if [ ! -e "$initrd_link" -a -e "/boot/initrd.img-$kversion" ]
        then
            ln -sf "boot/initrd.img-$kversion" "$initrd_link"
        fi
    fi
done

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
rm -f /etc/apt/apt.conf.d/00walt-build-cache
rm -rf /var/lib/walt-build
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
