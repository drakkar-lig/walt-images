ARG OS_TYPE
ARG OS_VERSION

# Raspberry Pi boot files built by walt-node-boot (git submodule);
# build.py sets this argument (see get_rpi_boot_builder() there).
ARG RPI_BOOT_BUILDER
FROM ${RPI_BOOT_BUILDER} AS rpi-boot-files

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

# Models 2B and 3B boot u-boot from their SD card, and its "bootz" command
# needs a compressed kernel image (zImage), so let the kernel build
# generate it too.
RUN sed -i -e 's/^KERNELNAME:=Image dtbs$/KERNELNAME:=Image zImage dtbs/' \
        target/linux/bcm27xx/Makefile && \
    grep -q '^KERNELNAME:=Image zImage dtbs$' target/linux/bcm27xx/Makefile

# Subtarget bcm2709 (armv7, 32 bit) supports models 2B, 3B, 3B+ and 4B
# with the same kernel (it includes the ethernet driver of the 4B).
# The openwrt configuration is the concatenation of the common one and
# the one of this image (see base/common/openwrt/openwrt.config).
COPY base/common/openwrt/make.sh base/common/openwrt/openwrt.config \
     base/common/openwrt/ccache.config /build-files/
COPY base/rpi32/openwrt/openwrt.config /build-files/openwrt-image.config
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
# the common ones (base/common/openwrt/kernel-config) and the ones of
# rpi boards (base/common/openwrt/rpi/kernel-config).
# These files are copied as late as possible to preserve the cache
# of previous build steps when they are modified.
COPY base/common/openwrt/kernel-config /build-files/kernel-config
COPY base/common/openwrt/rpi/kernel-config /build-files/kernel-config-rpi
COPY base/common/openwrt/rpi/openwrt.config /build-files/openwrt-rpi.config
RUN cat /build-files/openwrt-rpi.config >> .config && \
    make defconfig && \
    mkdir -p env && \
    cat /build-files/kernel-config /build-files/kernel-config-rpi \
        > env/kernel-config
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
        bin/targets/bcm27xx/bcm2709/openwrt-bcm27xx-bcm2709-rpi-2-rootfs.tar.gz
# These preinit scripts of the bcm27xx target restore a configuration
# backup from the SD card after a sysupgrade. On models 2B and 3B the SD
# card holds the WalT bootloader, and the script would mount it on /boot,
# so we remove them.
RUN rm /root/rootfs/lib/preinit/79_move_config \
       /root/rootfs/lib/preinit/81_set_root_part
COPY base/common/openwrt/rpi/install-boot-files.sh /build-files/
RUN /build-files/install-boot-files.sh arm zImage
COPY overlays/generic overlays/openwrt overlays/rpi overlays/rpi-uboot \
     overlays/rpi32-uboot overlays/rpi32-openwrt /root/rootfs/
# Like rpi32-debian and rpi32-alpine, all models boot u-boot, which runs
# the script /boot/common-rpi/start.uboot of the image (a single place for
# adapting the boot procedure, e.g. adding a kernel parameter): models 2B
# and 3B boot it from their SD card, and the firmware of models 3B+ and 4B
# loads it using TFTP (see config.txt: the 4B uses the 32-bit u-boot,
# since the kernel is a 32-bit one).
COPY --from=rpi-boot-files \
            /opt/boot_files/cmdline.txt \
            /opt/boot_files/config.txt \
            /opt/boot_files/u-boot-rpi-3-b.img \
            /opt/boot_files/u-boot-rpi-4-b.img \
    /root/rootfs/boot/common-rpi/
# when using firmware network boot (boot without a SD card), dtb will be loaded
# directly by firmware, and u-boot should not make a new TFTP request for it.
# the firmware-provided dtb has custom modifications that u-boot cannot apply
# when loading another dtb, thus bypassing this secondary dtb loading preserves
# us from problems.
RUN sed -i -e "s/$/ u-boot:preserve_dtb/" /root/rootfs/boot/common-rpi/cmdline.txt
RUN /build-files/rootfs.sh finalize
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
COPY --from=openwrt-builder /root/rootfs /
# set an entrypoint (handy when debugging)
ENTRYPOINT /bin/sh
