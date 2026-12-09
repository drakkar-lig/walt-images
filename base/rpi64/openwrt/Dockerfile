ARG OS_TYPE
ARG OS_VERSION

# Step 1: build the root filesystem
# ---------------------------------
# note: this build is based on the one of pc-x86-64-openwrt
# (see base/pc-x86-64/openwrt/README.md and base/common/openwrt).
FROM debian:trixie as openwrt-builder
ARG OS_VERSION
ARG OPENWRT_GIT="https://github.com/openwrt/openwrt.git"

# -- Install the packages we need for this build step --
COPY base/common/openwrt/install-build-deps.sh /build-files/
RUN /build-files/install-build-deps.sh

# -- Fetch the openwrt git repo --
RUN git clone --depth 1 --branch v${OS_VERSION} "${OPENWRT_GIT}" /root/openwrt

# -- Compile openwrt --
WORKDIR /root/openwrt
RUN ./scripts/feeds update -a && \
    ./scripts/feeds install -a

# Subtarget bcm2710 (aarch64, cortex-a53) is the one of the Pi 3, but its
# userspace also runs on the Pi 4 and Pi 5 (see build-files/kernel-config
# for the kernel).
# The openwrt configuration is the concatenation of the common one and
# the one of this image (see base/common/openwrt/openwrt.config).
COPY base/common/openwrt/make.sh base/common/openwrt/openwrt.config \
     base/common/openwrt/ccache.config /build-files/
COPY base/rpi64/openwrt/openwrt.config /build-files/openwrt-image.config
RUN cat /build-files/openwrt.config /build-files/ccache.config \
        /build-files/openwrt-image.config > .config && \
    make defconfig

# ccache: the compiler cache is a docker build cache mount (option
# "--mount=type=cache" of the compilation steps below), shared by the
# builds of the openwrt images. Its size is limited here, and the docker
# build cache garbage collector should keep it (see
# base/common/openwrt/README.md).
ENV CCACHE_MAXSIZE=20G

# When compiling openwrt as the "root" user,
# FORCE_UNSAFE_CONFIGURE=1 is needed.
# See base/common/openwrt/make.sh for how build errors are handled.
ARG FORCE_UNSAFE_CONFIGURE=1
RUN --mount=type=cache,id=openwrt-ccache,target=/ccache \
    /build-files/make.sh tools/compile
RUN [ ! -f .error_detected ]
RUN /build-files/make.sh download
RUN [ ! -f .error_detected ]
RUN --mount=type=cache,id=openwrt-ccache,target=/ccache \
    /build-files/make.sh toolchain/compile
RUN [ ! -f .error_detected ]
# The kernel configuration changes (applied last by openwrt, see
# LINUX_KCONFIG_LIST in include/target.mk) are the concatenation of
# the common ones (base/common/openwrt/kernel-config), the ones of
# rpi boards (base/common/openwrt/rpi/kernel-config) and the ones of
# this image (support of the Pi 4 and Pi 5, see kernel-config).
# These files are copied as late as possible to preserve the cache
# of previous build steps when they are modified.
COPY base/common/openwrt/kernel-config /build-files/kernel-config
COPY base/common/openwrt/rpi/kernel-config /build-files/kernel-config-rpi
COPY base/common/openwrt/rpi/openwrt.config /build-files/openwrt-rpi.config
COPY base/rpi64/openwrt/kernel-config /build-files/kernel-config-image
COPY base/rpi64/openwrt/openwrt-vpn.config /build-files/openwrt-vpn.config
RUN cat /build-files/openwrt-rpi.config /build-files/openwrt-vpn.config \
        >> .config && \
    make defconfig && \
    mkdir -p env && \
    cat /build-files/kernel-config /build-files/kernel-config-rpi \
        /build-files/kernel-config-image > env/kernel-config
# "make defconfig" silently drops unknown options (e.g., a wrong package
# name), so check that the options of openwrt-vpn.config were kept.
RUN for opt in $(grep '^CONFIG_' /build-files/openwrt-vpn.config); do \
        grep -qx "$opt" .config || { echo "Missing in .config: $opt"; exit 1; }; \
    done
# Remove the build trees we no longer need, in the same step, so that they
# are not stored in the docker build cache (see clean-build-tree.sh;
# use --build-arg KEEP_BUILD_DIR=1 to keep them).
COPY base/common/openwrt/clean-build-tree.sh /build-files/
ARG KEEP_BUILD_DIR=0
RUN --mount=type=cache,id=openwrt-ccache,target=/ccache \
    /build-files/make.sh world && \
    CCACHE_DIR=/ccache staging_dir/host/bin/ccache --show-stats && \
    /build-files/clean-build-tree.sh
RUN [ ! -f .error_detected ]

# -- Create the image root filesystem --
COPY base/common/openwrt/rootfs.sh base/common/openwrt/dev-content.tar.gz \
     base/common/openwrt/firewall-walt-zone /build-files/
RUN /build-files/rootfs.sh extract \
        bin/targets/bcm27xx/bcm2710/openwrt-bcm27xx-bcm2710-rpi-3-rootfs.tar.gz
# These preinit scripts of the bcm27xx target restore a configuration
# backup from the SD card after a sysupgrade. They are useless on WalT
# nodes and they would mount the SD card (if any) on /boot, so we remove
# them.
RUN rm /root/rootfs/lib/preinit/79_move_config \
       /root/rootfs/lib/preinit/81_set_root_part
COPY base/common/openwrt/rpi/install-boot-files.sh /build-files/
RUN /build-files/install-boot-files.sh arm64 Image
COPY overlays/generic overlays/openwrt overlays/rpi overlays/rpi5-vpn \
     overlays/rpi64-openwrt /root/rootfs/
RUN /build-files/rootfs.sh finalize
# WalT VPN support (Raspberry Pi 5 VPN nodes, see overlay rpi5-vpn and
# the WalT documentation, vpn-boot.md):
# - compile tap-wrap (VPN tunnel) with the openwrt toolchain
# - enable the service which enrolls the node in the VPN
# - since the EEPROM of a VPN node holds its VPN credentials, lock the
#   root password (as in rpi64-debian): no root login on the serial
#   console nor in LuCI until the user sets a password. The walt server
#   still connects as root using its ssh key.
RUN STAGING_DIR=$(realpath staging_dir) && export STAGING_DIR && \
    $(ls staging_dir/toolchain-*/bin/*-openwrt-linux-musl-gcc) -O2 \
        -o /root/rootfs/usr/bin/tap-wrap \
        /root/rootfs/usr/share/walt-vpn/tap-wrap.c
# (walt-vpn-auto-enroll calls "flashrom", which is named flashrom-spi in
# the openwrt package we use)
# (/bin/walt-vpn-auto-enroll: WalT servers >= v11 override it there)
RUN ln -s ../init.d/walt-vpn-auto-enroll \
          /root/rootfs/etc/rc.d/S99walt-vpn-auto-enroll && \
    mv /root/rootfs/usr/bin/walt-vpn-auto-enroll /root/rootfs/bin/ && \
    ln -s flashrom-spi /root/rootfs/usr/sbin/flashrom && \
    sed -i -e 's/^root:[^:]*:/root:*:/' /root/rootfs/etc/shadow
# Generate the initramfs (see initramfs/init: network setup, VPN tunnel
# if relevant, NFS root mount).
COPY base/rpi64/openwrt/initramfs /build-files/initramfs
RUN /build-files/initramfs/make-initramfs.sh /root/rootfs \
        /root/rootfs/boot/initramfs-walt
# Generate /boot/rpi-5-b/boot.img (HTTP boot of VPN nodes) and check the
# boot files (no broken symlinks). The script works on /boot, so we
# temporarily move the boot directory of the image there.
RUN apt-get update && apt-get install -y mtools dosfstools && \
    rm -rf /var/lib/apt/lists /var/cache/apt
RUN rmdir /boot && mv /root/rootfs/boot /boot && \
    WALT_VPN_DIR=/root/rootfs/usr/share/walt-vpn /boot/update-boot-files.sh && \
    mv /boot /root/rootfs/boot

# Step 2: Build the final image
# -----------------------------
FROM --platform=linux/arm64 scratch
# specify which node models this image can handle
LABEL walt.node.models=rpi-3-b-plus,rpi-4-b,rpi-5-b
# specify min walt server version needed
LABEL walt.server.minversion=5
# copy file tree prepared above
COPY --from=openwrt-builder /root/rootfs /
# set an entrypoint (handy when debugging)
ENTRYPOINT /bin/sh

# optional VPN features of the boot procedure, for Raspberry Pi 5 VPN nodes
# (sd-cache: the initramfs manages the SD card cache of the boot files;
# wifi-boot: the initramfs can connect over Wi-Fi; see
# base/common/rpi5-vpn/README.md)
LABEL walt.vpn.features=sd-cache,wifi-boot
