#!/bin/sh
# Usage: make-initramfs.sh <rootfs> <output-file> [<module>...]
#
# Generate the initramfs of rpi64-openwrt (gzip-compressed cpio archive)
# from the files of the image root filesystem <rootfs>: busybox, the
# binaries needed by the WalT VPN client (see overlay rpi5-vpn) and
# their libraries, and the scripts of this directory.
# The optional <module> arguments are kernel modules of <rootfs> (e.g.
# "tun", when the kernel does not include the TUN driver) to copy to the
# initramfs, at /lib/modules/<kernel-version>/<module>.ko: the init script
# loads them (they are listed in /etc/initramfs-modules). The modules of
# OPTIONAL_MODULES are copied too if the kernel does not include them.
# If the image supports Wi-Fi (wpa_supplicant and the driver of the Wi-Fi
# chip of the Raspberry Pi 5), the files needed for the VPN over Wi-Fi
# are copied too (see walt-vpn-tools).
# Runs on the build host, thus it does not execute the binaries of
# <rootfs> (the libraries are found using readelf).
set -e

THIS_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOTFS="$(realpath "$1")"
OUTPUT="$(realpath "$2")"
shift 2
MODULES="$*"
BINARIES="/bin/busybox /usr/bin/ssh /usr/bin/ssh-agent /usr/bin/ssh-add
          /usr/bin/tap-wrap /usr/bin/curl"
# SD card cache of the boot files (FAT filesystem; see walt-vpn-tools)
# (the init script loads the modules in alphabetical order: fat before
# vfat)
OPTIONAL_MODULES="fat vfat nls_cp437 nls_iso8859-1"
# VPN over Wi-Fi: these modules are not loaded at startup, but with
# "modprobe brcmfmac" (kmodloader loads the dependencies, and brcmfmac
# loads its vendor module, e.g. brcmfmac-wcc, with modprobe too).
WIFI_MODULES="compat cfg80211 brcmutil brcmfmac brcmfmac-wcc brcmfmac-cyw"
WIFI_FILES="/usr/sbin/wpa_supplicant /lib/firmware/regulatory.db
            /lib/firmware/brcm/brcmfmac43455-sdio.*
            /lib/firmware/cypress/cyfmac43455-sdio.*"
LIB_DIRS="/lib /usr/lib"

INITRAMFS="$(mktemp -d)"
cd "$INITRAMFS"

copy_file() {
    mkdir -p ".$(dirname "$1")"
    cp -a "$ROOTFS$1" ".$1"
}

# copy a library given by its name (and the file of a symlink to it)
copy_lib() {
    local lib="$1" dir path
    for dir in $LIB_DIRS
    do
        path="$dir/$lib"
        [ -e "$ROOTFS$path" ] || continue
        [ -e ".$path" ] && return 0
        copy_file "$path"
        if [ -L "$ROOTFS$path" ]
        then
            copy_lib "$(basename "$(readlink "$ROOTFS$path")")"
        else
            copy_deps "$path"
        fi
        return 0
    done
    echo "make-initramfs.sh: library $lib not found." >&2
    return 1
}

# copy the libraries needed by a binary, and the dynamic loader
copy_deps() {
    local lib
    if [ ! -f "$ROOTFS$1" ]
    then
        echo "make-initramfs.sh: $1 not found." >&2
        exit 1
    fi
    for lib in $(readelf -d "$ROOTFS$1" | \
                 sed -n 's/.*(NEEDED).*\[\(.*\)\]/\1/p')
    do
        copy_lib "$lib"
    done
    for lib in $(readelf -l "$ROOTFS$1" | \
                 sed -n 's/.*interpreter: \(.*\)\]/\1/p')
    do
        copy_lib "$(basename "$lib")"
    done
}

# path of the file a symlink of <rootfs> points to (in <rootfs>)
resolve() {
    local path="$1" target
    while [ -L "$ROOTFS$path" ]
    do
        target="$(readlink "$ROOTFS$path")"
        case "$target" in
            /*) path="$target" ;;
            *)  path="$(dirname "$path")/$target" ;;
        esac
    done
    echo "$path"
}

# binaries: copy the file itself, even if the binary is a symlink
# (e.g., /usr/bin/ssh -> /usr/libexec/ssh-openssh)
for binary in $BINARIES
do
    file="$(resolve "$binary")"
    mkdir -p ".$(dirname "$binary")"
    cp "$ROOTFS$file" ".$binary"
    copy_deps "$file"
done

# busybox applets (symlinks to busybox in the image)
for dir in /bin /sbin /usr/bin /usr/sbin
do
    for f in "$ROOTFS$dir"/*
    do
        if [ -L "$f" ] && [ "$(basename "$(readlink "$f")")" = busybox ]
        then
            copy_file "$dir/$(basename "$f")"
        fi
    done
done

# commands used by the scripts which may be provided by another package
# than busybox (e.g., /sbin/ip is ip-tiny in chirpstack): copy them if the
# loop above did not.
for cmd in /sbin/ip
do
    if [ ! -e ".$cmd" ]
    then
        file="$(resolve "$cmd")"
        mkdir -p ".$(dirname "$file")" ".$(dirname "$cmd")"
        cp "$ROOTFS$file" ".$file"
        [ "$file" = "$cmd" ] || ln -sf "$file" ".$cmd"
        copy_deps "$file"
    fi
done

# kernel modules
# (kmodloader fails if /lib/modules/<kernel-version> does not exist, even
# when given the path of a module)
for module in $OPTIONAL_MODULES
do
    if ls "$ROOTFS"/lib/modules/*/"$module.ko" >/dev/null 2>&1
    then
        MODULES="$MODULES $module"
    fi
done
for module in $MODULES
do
    path="$(ls "$ROOTFS"/lib/modules/*/"$module.ko" 2>/dev/null | head -n 1)"
    if [ -z "$path" ]
    then
        echo "make-initramfs.sh: module $module not found." >&2
        exit 1
    fi
    kdir="lib/modules/$(basename "$(dirname "$path")")"
    mkdir -p "$kdir"
    cp "$path" "$kdir/"
done
mkdir -p etc
echo $MODULES > etc/initramfs-modules
WIFI=""
if [ -e "$ROOTFS/usr/sbin/wpa_supplicant" ] &&
   ls "$ROOTFS"/lib/modules/*/brcmfmac.ko >/dev/null 2>&1
then
    WIFI=1
    for module in $WIFI_MODULES
    do
        path="$(ls "$ROOTFS"/lib/modules/*/"$module.ko" | head -n 1)"
        kdir="lib/modules/$(basename "$(dirname "$path")")"
        mkdir -p "$kdir"
        cp "$path" "$kdir/"
    done
    for pattern in $WIFI_FILES
    do
        for path in "$ROOTFS"$pattern
        do
            copy_file "${path#$ROOTFS}"
        done
    done
    # wpa_supplicant is a symlink to the multi-call binary wpad
    # (copy_file copied the symlink only)
    rm usr/sbin/wpa_supplicant
    cp "$ROOTFS/$(resolve /usr/sbin/wpa_supplicant)" usr/sbin/wpa_supplicant
    copy_deps /usr/sbin/wpa_supplicant
fi
if [ -n "$MODULES$WIFI" ]
then
    # openwrt's insmod and modprobe are kmodloader (it acts according to
    # its name)
    mkdir -p sbin
    cp "$ROOTFS/sbin/kmodloader" sbin/
    copy_deps /sbin/kmodloader
    ln -sf kmodloader sbin/insmod
    ln -sf kmodloader sbin/modprobe
fi

mkdir -p proc sys dev run etc root tmp newroot scripts
cp "$THIS_DIR/init" .
cp "$THIS_DIR/walt-vpn-os" scripts/
cp "$ROOTFS"/usr/share/walt-vpn/initramfs/* scripts/
find . | cpio -o -H newc -R 0:0 --quiet | gzip -9 > "$OUTPUT"
cd /
rm -rf "$INITRAMFS"
