#!/bin/sh
# Prepare the root filesystem of an openwrt image at /root/rootfs.
#
# usage:
# rootfs.sh extract <rootfs-archive>
#   Extract the root filesystem built by openwrt, and apply the
#   changes needed to run it on a read-only NFS root.
# rootfs.sh finalize
#   To be called once the overlays of the image are copied to
#   /root/rootfs.
set -e
ROOTFS=/root/rootfs
COMMON_DIR="$(realpath "$(dirname "$0")")"

case "$1" in
extract)
    archive="$(realpath "$2")"
    mkdir -p $ROOTFS
    cd $ROOTFS
    tar xf "$archive"
    # The NFS root is read-only, so the device files needed at bootup
    # cannot be created on the fly.
    tar -C dev -xf "$COMMON_DIR/dev-content.tar.gz"
    # The network service (netifd) and the firewall are kept enabled.
    # However, the network interface connected to walt-net is configured
    # before the OS starts (NFS root) and must not be managed by netifd,
    # so it is not declared in /etc/config/network (see overlays/openwrt).
    # Instead, the firewall zone 'walt' (accepting all traffic, since the
    # node must remain reachable by the server) refers to its network
    # device, which is detected at bootup by /etc/init.d/walt-net.
    # (and since this interface is not declared in /etc/config/network,
    # dnsmasq cannot serve DHCP on walt-net.)
    cat "$COMMON_DIR/firewall-walt-zone" >> etc/config/firewall
    # WalT needs [image]:/run to be present
    mkdir -p etc/walt usr/bin run
    ;;
finalize)
    cd $ROOTFS
    ln -sf ../init.d/walt-net etc/rc.d/S18walt-net
    ;;
*)
    echo "usage: $0 extract <rootfs-archive> | finalize" >&2
    exit 1
    ;;
esac
