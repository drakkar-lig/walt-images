# Raspberry Pi boot files built by walt-node-boot (git submodule);
# build.py sets this argument (see get_rpi_boot_builder() there).
ARG RPI_BOOT_BUILDER
FROM ${RPI_BOOT_BUILDER} AS rpi-boot-files

# Step 1: build the root filesystem
# ---------------------------------
FROM debian:trixie as chirpstack-builder
ARG SRC_DIR="."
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
COPY $SRC_DIR/build-files /build-files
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
ARG ENV=full_raspberrypi_bcm27xx_bcm2709
RUN ln -sf ${ENV}/files conf/files && \
    ln -sf ${ENV}/patches conf/patches && \
    cp conf/${ENV}/.config openwrt/.config
RUN cd openwrt && quilt push -a

# Like image rpi32-openwrt, models boot u-boot, and its "bootz" command
# needs a compressed kernel image (zImage), so let the kernel build
# generate it too.
RUN sed -i -e 's/^KERNELNAME:=Image dtbs$/KERNELNAME:=Image zImage dtbs/' \
        openwrt/target/linux/bcm27xx/Makefile && \
    grep -q '^KERNELNAME:=Image zImage dtbs$' openwrt/target/linux/bcm27xx/Makefile

# avoid downloading precompiled archives from ci-artifacts.rust-lang.org
# because they remove old ones after some time, so we may get
# failures there, sometimes.
RUN sed -i -e "s/download-ci-llvm=true/download-ci-llvm=false/" \
    /workdir/openwrt/package/feeds/packages/rust/Makefile

# 2. Update OpenWRT config and compile it
WORKDIR /workdir/openwrt
# File build-files/openwrt.config contains only the changes
# comparing to the default configuration. It has been generated
# by running:
# $ make menuconfig
# $ ./scripts/diffconfig.sh > openwrt.config
COPY base/common/openwrt/ccache.config /build-files/ccache.config
RUN /build-files/merge_config.sh -m .config \
       /build-files/openwrt.config /build-files/ccache.config && \
    make defconfig

# ccache: the compiler cache is a docker build cache mount (option
# "--mount=type=cache" of the compilation steps below), shared by the
# builds of the openwrt images. Its size is limited here, and the docker
# build cache garbage collector should keep it (see
# base/common/openwrt/README.md).
ENV CCACHE_MAXSIZE=20G

# File build-files/kernel-config was obtained using this method:
# $ pwd
# /workdir/openwrt
# $ export FORCE_UNSAFE_CONFIGURE=1
# $ nice make -j$(nproc) kernel_menuconfig CONFIG_TARGET=env
# [...select additional kernel options...]
# $
# This generates the file at /workdir/openwrt/env/kernel-config.
#
# The additional options we selected are:
# * Initial RAM filesystem and RAM disk (initramfs/initrd) support
# * Support initial ramdisk/ramfs compressed using gzip
# * NFS v4.1 & v4.2 client filesystem versions
# * FUSE filesystem 
# * Support for exposing this kernel config at /proc/config.gz
RUN mkdir env
RUN cp /build-files/kernel-config env/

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
# This is the same procedure as image rpi32-openwrt (see
# base/rpi32/openwrt/Dockerfile and base/common/openwrt/README.md),
# including the boot procedure based on u-boot.
COPY base/common/openwrt/rootfs.sh base/common/openwrt/dev-content.tar.gz \
     base/common/openwrt/firewall-walt-zone /build-files/
RUN /build-files/rootfs.sh extract \
        $(ls bin/targets/bcm27xx/bcm2709/*-rpi-2-rootfs.tar.gz)
# These preinit scripts of the bcm27xx target restore a configuration
# backup from the SD card after a sysupgrade. On models 2B and 3B the SD
# card holds the WalT bootloader, and the script would mount it on /boot,
# so we remove them.
RUN rm /root/rootfs/lib/preinit/79_move_config \
       /root/rootfs/lib/preinit/81_set_root_part
COPY base/common/openwrt/rpi/install-boot-files.sh /build-files/
RUN /build-files/install-boot-files.sh arm zImage
# We need to tune a few things to run the OS on NFS
# (see README-openwrt-on-nfs.md): this is done by overlay openwrt.
# This overlay also replaces the uci-defaults script of chirpstack which
# sets a hostname "chirpstack-<hexa>": we want to keep the hostname
# provided by the walt server instead, i.e., the walt node name.
COPY overlays/generic overlays/openwrt overlays/rpi overlays/rpi-uboot \
     overlays/rpi32-uboot overlays/rpi32-openwrt /root/rootfs/
COPY --from=rpi-boot-files \
            /opt/boot_files/cmdline.txt \
            /opt/boot_files/config.txt \
            /opt/boot_files/u-boot-rpi-3-b.img \
            /opt/boot_files/u-boot-rpi-4-b.img \
    /root/rootfs/boot/common-rpi/
RUN sed -i -e "s/$/ u-boot:preserve_dtb/" /root/rootfs/boot/common-rpi/cmdline.txt
RUN /build-files/rootfs.sh finalize
# We disable the dnsmasq service OpenWRT provides, because it
# would overwrite /etc/resolv.conf, and the node will not
# really be an IP gateway anyway
RUN rm /root/rootfs/etc/rc.d/S*dnsmasq
# Chirpstack turns the wifi interface into an access point with a
# well-known key, in a firewall zone which accepts all input traffic: we
# keep this configuration but disable this access point by default (users
# may enable it, see this script).
COPY $SRC_DIR/uci-defaults/99_walt_disable_ap /root/rootfs/etc/uci-defaults/
# Generate the u-boot files (start.uboot, initramfs-empty.uboot and the
# FIT image). The scripts work on /boot, so we temporarily move the boot
# directory of the image there.
RUN rmdir /boot && mv /root/rootfs/boot /boot && \
    /boot/update-boot-files.sh && \
    mv /boot /root/rootfs/boot

# Step 2: Build the final image
# -----------------------------
FROM --platform=linux/arm/v7 scratch
# specify which node models this image can handle
LABEL walt.node.models=rpi-2-b,rpi-3-b,rpi-3-b-plus,rpi-4-b
# specify min walt server version needed
LABEL walt.server.minversion=5
# copy file tree prepared above
COPY --from=chirpstack-builder /root/rootfs /
# set an entrypoint (handy when debugging)
ENTRYPOINT /bin/sh
