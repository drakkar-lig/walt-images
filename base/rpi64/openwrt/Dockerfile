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
     /build-files/
COPY base/rpi64/openwrt/openwrt.config /build-files/openwrt-image.config
RUN cat /build-files/openwrt.config /build-files/openwrt-image.config \
        > .config && \
    make defconfig

# When compiling openwrt as the "root" user,
# FORCE_UNSAFE_CONFIGURE=1 is needed.
# See base/common/openwrt/make.sh for how build errors are handled.
ARG FORCE_UNSAFE_CONFIGURE=1
RUN /build-files/make.sh tools/compile
RUN [ ! -f .error_detected ]
RUN /build-files/make.sh download
RUN [ ! -f .error_detected ]
RUN /build-files/make.sh toolchain/compile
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
RUN cat /build-files/openwrt-rpi.config >> .config && \
    make defconfig && \
    mkdir -p env && \
    cat /build-files/kernel-config /build-files/kernel-config-rpi \
        /build-files/kernel-config-image > env/kernel-config
RUN /build-files/make.sh world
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
COPY overlays/generic overlays/openwrt overlays/rpi overlays/rpi64-openwrt \
     /root/rootfs/
RUN /build-files/rootfs.sh finalize
# Check the boot files (no broken symlinks). The script works on /boot,
# so we temporarily move the boot directory of the image there.
RUN rmdir /boot && mv /root/rootfs/boot /boot && \
    /boot/update-boot-files.sh && \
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
