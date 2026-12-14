# Step 1: build the root filesystem
# ---------------------------------
# This build is based on the one of rpi32-chirpstack (see
# featured/rpi32-chirpstack/Dockerfile), with the chirpstack environment
# of the Raspberry Pi 5 (subtarget bcm2712). Like rpi64-openwrt, the
# firmware boots the kernel and an initramfs directly (no u-boot), and the
# image supports Raspberry Pi 5 VPN nodes (see base/common/rpi5-vpn).
FROM debian:trixie as chirpstack-builder
ARG MERGE_CONFIG_URL="https://raw.githubusercontent.com/u-boot/u-boot/refs/tags/v2025.10/scripts/kconfig/merge_config.sh"
ARG CS_GW_OS_GIT="https://github.com/chirpstack/chirpstack-gateway-os.git"
ARG CS_GW_OS_TAG="v4.10.1"

# -- Install the packages we need for this build step --
# (same as the openwrt images, see base/common/openwrt)
COPY base/common/openwrt/install-build-deps.sh /build-files/
RUN /build-files/install-build-deps.sh

# -- Fetch everything we need for the build --
# 1. chirpstack-gateway-os github repo
RUN git clone "${CS_GW_OS_GIT}" /workdir
RUN cd /workdir && \
    git checkout -b "${CS_GW_OS_TAG}" "${CS_GW_OS_TAG}"
# 2. local files
COPY base/common/openwrt/make.sh /build-files/
# 3. a tool for merging openwrt config files
RUN wget -O /build-files/merge_config.sh ${MERGE_CONFIG_URL} && \
    chmod +x /build-files/merge_config.sh

# -- Compile chirpstack OS --
# chirpstack OS is openwrt + a few patches.
# 1. Prepare the build
WORKDIR /workdir

ARG QUILT_PATCHES="/workdir/conf/patches"
# adapted from <cs-os-gw>/Makefile init target
RUN git submodule init && \
    git submodule update && \
    cp feeds.conf.default openwrt/feeds.conf.default && \
    ln -s ../conf/files openwrt/files && \
    openwrt/scripts/feeds update -a && \
    openwrt/scripts/feeds install -a

# adapted from <cs-os-gw>/README.md
# and <cs-os-gw>/Makefile switch-env target
# (the 64-bit environment of chirpstack is the one of the Raspberry Pi 5)
ARG ENV=full_raspberrypi_bcm27xx_bcm2712
RUN ln -sf ${ENV}/files conf/files && \
    ln -sf ${ENV}/patches conf/patches && \
    cp conf/${ENV}/.config openwrt/.config
RUN cd openwrt && quilt push -a

# avoid downloading precompiled archives from ci-artifacts.rust-lang.org
# (see featured/rpi32-chirpstack/Dockerfile)
RUN sed -i -e "s/download-ci-llvm=true/download-ci-llvm=false/" \
    /workdir/openwrt/package/feeds/packages/rust/Makefile

# 2. Update OpenWRT config and compile it
WORKDIR /workdir/openwrt
# The configuration changes are the ones of rpi32-chirpstack, and the
# packages needed for the WalT VPN support (the same as rpi64-openwrt).
COPY featured/rpi32-chirpstack/build-files/openwrt.config \
     /build-files/openwrt.config
COPY base/rpi64/openwrt/openwrt-vpn.config /build-files/openwrt-vpn.config
COPY base/common/openwrt/ccache.config /build-files/ccache.config
RUN /build-files/merge_config.sh -m .config \
       /build-files/openwrt.config /build-files/openwrt-vpn.config \
       /build-files/ccache.config && \
    make defconfig
# "make defconfig" silently drops unknown options (e.g., a wrong package
# name), so check that the options of openwrt-vpn.config were kept.
RUN for opt in $(grep '^CONFIG_' /build-files/openwrt-vpn.config); do \
        grep -qx "$opt" .config || { echo "Missing in .config: $opt"; exit 1; }; \
    done

# ccache: the compiler cache is a docker build cache mount (option
# "--mount=type=cache" of the compilation steps below), shared by the
# builds of the openwrt images. Its size is limited here, and the docker
# build cache garbage collector should keep it (see
# base/common/openwrt/README.md).
ENV CCACHE_MAXSIZE=20G

# Kernel configuration changes: the ones of rpi32-chirpstack, and the ones
# of this image (see build-files/kernel-config).
COPY featured/rpi32-chirpstack/build-files/kernel-config \
     /build-files/kernel-config
COPY featured/rpi64-chirpstack/build-files/kernel-config \
     /build-files/kernel-config-image
RUN mkdir env && \
    cat /build-files/kernel-config /build-files/kernel-config-image \
        > env/kernel-config

# When compiling openwrt as the "root" user,
# FORCE_UNSAFE_CONFIGURE=1 is needed.
ARG FORCE_UNSAFE_CONFIGURE=1
RUN --mount=type=cache,id=openwrt-ccache,target=/ccache \
    /build-files/make.sh tools/compile
RUN [ ! -f .error_detected ]
RUN /build-files/make.sh download
RUN [ ! -f .error_detected ]
RUN --mount=type=cache,id=openwrt-ccache,target=/ccache \
    /build-files/make.sh toolchain/compile
RUN [ ! -f .error_detected ]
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

# 3. Create image root filesystem
# Same procedure as rpi64-openwrt (see base/rpi64/openwrt/Dockerfile).
COPY base/common/openwrt/rootfs.sh base/common/openwrt/dev-content.tar.gz \
     base/common/openwrt/firewall-walt-zone /build-files/
RUN /build-files/rootfs.sh extract \
        $(ls bin/targets/bcm27xx/bcm2712/*-rpi-5-rootfs.tar.gz)
# These preinit scripts of the bcm27xx target restore a configuration
# backup from the SD card after a sysupgrade: they are useless on WalT
# nodes and would mount the SD card (if any) on /boot.
RUN rm /root/rootfs/lib/preinit/79_move_config \
       /root/rootfs/lib/preinit/81_set_root_part
COPY base/common/openwrt/rpi/install-boot-files.sh /build-files/
RUN /build-files/install-boot-files.sh arm64 Image
# We need to tune a few things to run the OS on NFS
# (see featured/rpi32-chirpstack/README-openwrt-on-nfs.md): this is done
# by overlay openwrt. This overlay also replaces the uci-defaults script
# of chirpstack which sets a hostname "chirpstack-<hexa>": we want to keep
# the hostname provided by the walt server instead, i.e., the walt node
# name.
# The boot files and the VPN enrollment service are the ones of
# rpi64-openwrt, but this image only supports the Raspberry Pi 5, so we
# remove the directories of the other models.
COPY overlays/generic overlays/openwrt overlays/rpi overlays/rpi5-vpn \
     overlays/rpi64-openwrt /root/rootfs/
RUN rm -r /root/rootfs/boot/rpi-3-b-plus /root/rootfs/boot/rpi-4-b
RUN /build-files/rootfs.sh finalize
# We disable the dnsmasq service OpenWRT provides, because it
# would overwrite /etc/resolv.conf, and the node will not
# really be an IP gateway anyway
RUN rm /root/rootfs/etc/rc.d/S*dnsmasq
# Chirpstack turns the wifi interface into an access point with a
# well-known key, in a firewall zone which accepts all input traffic: we
# keep this configuration but disable this access point by default (users
# may enable it, see this script).
COPY featured/rpi32-chirpstack/uci-defaults/99_walt_disable_ap /root/rootfs/etc/uci-defaults/
# WalT VPN support, as in rpi64-openwrt (see base/rpi64/openwrt/Dockerfile):
# tap-wrap, enrollment service, flashrom name, root password locked.
RUN STAGING_DIR=$(realpath staging_dir) && export STAGING_DIR && \
    $(ls staging_dir/toolchain-*/bin/*-openwrt-linux-musl-gcc) -O2 \
        -o /root/rootfs/usr/bin/tap-wrap \
        /root/rootfs/usr/share/walt-vpn/tap-wrap.c
# (/bin/walt-vpn-auto-enroll: WalT servers >= v11 override it there)
RUN ln -s ../init.d/walt-vpn-auto-enroll \
          /root/rootfs/etc/rc.d/S99walt-vpn-auto-enroll && \
    mv /root/rootfs/usr/bin/walt-vpn-auto-enroll /root/rootfs/bin/ && \
    ln -s flashrom-spi /root/rootfs/usr/sbin/flashrom && \
    sed -i -e 's/^root:[^:]*:/root:*:/' /root/rootfs/etc/shadow
# Generate the initramfs (see base/rpi64/openwrt/initramfs/init); it loads
# the tun module (see build-files/kernel-config).
COPY base/rpi64/openwrt/initramfs /build-files/initramfs
RUN /build-files/initramfs/make-initramfs.sh /root/rootfs \
        /root/rootfs/boot/initramfs-walt tun
# Generate /boot/rpi-5-b/boot.img (HTTP boot of VPN nodes) and check the
# boot files. The script works on /boot, so we temporarily move the boot
# directory of the image there.
RUN apt-get update && apt-get install -y mtools dosfstools && \
    rm -rf /var/lib/apt/lists /var/cache/apt
RUN rmdir /boot && mv /root/rootfs/boot /boot && \
    WALT_VPN_DIR=/root/rootfs/usr/share/walt-vpn /boot/update-boot-files.sh && \
    mv /boot /root/rootfs/boot

# Step 2: Build the final image
# -----------------------------
FROM --platform=linux/arm64 scratch
# specify which node models this image can handle
LABEL walt.node.models=rpi-5-b
# specify min walt server version needed
LABEL walt.server.minversion=5
# copy file tree prepared above
COPY --from=chirpstack-builder /root/rootfs /
# set an entrypoint (handy when debugging)
ENTRYPOINT /bin/sh

# optional VPN features of the boot procedure, for Raspberry Pi 5 VPN nodes
# (sd-cache: the initramfs manages the SD card cache of the boot files;
# wifi-boot: the initramfs can connect over Wi-Fi; see
# base/common/rpi5-vpn/README.md)
LABEL walt.vpn.features=sd-cache,wifi-boot
