ARG OS_TYPE
ARG OS_VERSION

# Step 1: build the root filesystem
# ---------------------------------
# note: this build is based on the one of featured/rpi32-chirpstack
# (chirpstack gateway OS is openwrt + a few patches).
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

# notes:
#
# In its default configuration, openwrt does not work properly on
# a network filesystem root. Initial work on this was done by
# Rémy Grunblatt and his conclusions are described at:
# https://forum.openwrt.org/t/preventing-the-init-to-mess-with-my-nfs-root-and-network/50357/8
#
# openwrt usually tries to reinit its network interfaces when booting up:
# 1. at preinit unless INITRAMFS env variable is set to 1
# 2. at preinit to handle failsafe mode unless failsafe mode is disabled
#    in menuconfig
# 3. when starting /etc/rc.d/S20network
#
# Reiniting walt network interface obviously causes issues with the network root
# filesystem. We can easily bypass 1 and 2 by providing the appropriate
# settings in the initramfs script and in menuconfig.
# Point 3 is harder to solve, because the service starts a binary
# called 'netifd' which reconfigures the interfaces when starting up,
# by making use of ioctl() calls. So we just ensure the walt network
# interface is not declared in /etc/config/network (see below).
#
# The openwrt configuration is the concatenation of the common one
# (base/common/openwrt/openwrt.config) and the one of this image
# (build-files/openwrt.config). These files contain only the changes
# comparing to the default configuration (packages pulled as dependencies
# are omitted, "make defconfig" selects them).
# (unlike chirpstack, the openwrt tree has no initial .config file,
# so we can just copy these files and let "make defconfig" expand them.)
COPY base/common/openwrt/make.sh base/common/openwrt/openwrt.config \
     base/common/openwrt/ccache.config /build-files/
COPY base/pc-x86-64/openwrt/build-files/openwrt.config \
     /build-files/openwrt-image.config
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
# The kernel configuration changes are applied last by openwrt (see
# LINUX_KCONFIG_LIST in include/target.mk): they are the concatenation of
# base/common/openwrt/kernel-config and build-files/kernel-config.
# We add fuse and nfs client (v3, v4.1, v4.2) as builtin features in
# the kernel (works better than trying to use the separate kernel modules
# available from the global openwrt menuconfig, especially considering
# the several nfs versions), and expose the kernel config at
# /proc/config.gz, and disable microcode late loading (we do not want
# the CPU microcode to be updated at runtime on experimentation nodes).
# The files also list the kernel options these
# changes make visible, for the kernel "oldconfig" step to run
# non-interactively.
# See README.md for how to update them.
# (these files are copied as late as possible to preserve the cache
# of previous build steps when they are modified.)
COPY base/common/openwrt/kernel-config /build-files/kernel-config
COPY base/pc-x86-64/openwrt/build-files/kernel-config \
     /build-files/kernel-config-image
RUN mkdir -p env && \
    cat /build-files/kernel-config /build-files/kernel-config-image \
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
        bin/targets/x86/64/openwrt-x86-64-generic-rootfs.tar.gz
COPY overlays/generic overlays/openwrt overlays/ipxe \
     overlays/spec-ipxe \
     overlays/pc /root/rootfs/
RUN /build-files/rootfs.sh finalize
WORKDIR /root/rootfs/boot
RUN rm -f common-ipxe/start-generic-nbfs.ipxe  # kernel is too old for NBFS
RUN rm -f System.map-lts config-lts vmlinuz-lts initramfs-lts

# create initramfs
COPY base/pc-x86-64/openwrt/initrd_skeleton /root/initrd
RUN mkdir -p /root/initrd/sbin
COPY base/pc-x86-64/openwrt/create_initramfs.sh /root
RUN /root/create_initramfs.sh

# finalize image root filesystem
RUN cp /root/openwrt/bin/targets/x86/64/*-kernel.bin /root/initramfs.cpio.gz .
WORKDIR /root/rootfs/boot/common-pc
RUN ln -sf ../*-kernel.bin kernel
RUN ln -sf ../initramfs.cpio.gz initrd

# Step 2: Build the final image
# -----------------------------
FROM scratch
# specify which node models this image can handle
LABEL walt.node.models=pc-x86-64
# specify min walt server version needed
LABEL walt.server.minversion=5
# copy file tree prepared above
COPY --from=openwrt-builder /root/rootfs /
# set an entrypoint (handy when debugging)
ENTRYPOINT /bin/sh
