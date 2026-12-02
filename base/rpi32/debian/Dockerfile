# arguments needed in FROM statements
ARG OS_TYPE
ARG OS_VERSION

# Raspberry Pi boot files built by walt-node-boot (git submodule);
# build.py sets this argument (see get_rpi_boot_builder() there).
ARG RPI_BOOT_BUILDER
FROM ${RPI_BOOT_BUILDER} AS rpi-boot-files

FROM debian:trixie as builder

# arguments needed in image build steps
ARG OS_TYPE
ARG OS_VERSION
ARG KERNEL_VERSION
ARG KERNEL_ARCHIVE

# builder image
# *************

# setup package management
RUN echo 'debconf debconf/frontend select Noninteractive' | debconf-set-selections

# install packages
RUN apt-get update && apt-get upgrade -y && apt-get install -y \
    vim net-tools procps subversion make gcc g++ libncurses5-dev bzip2 \
    wget cpio python3 unzip bc kpartx dosfstools debootstrap debian-archive-keyring \
    git flex bison pkg-config zlib1g-dev libglib2.0-dev \
    libpixman-1-dev gcc-arm-linux-gnueabi gcc-aarch64-linux-gnu libssl-dev kmod \
    dpkg-dev debhelper bash-completion shellcheck rdfind && \
    apt-get clean

# get and run script to populate rootfs
COPY base/common/populate_rpi_rootfs.sh /root
RUN nice /root/populate_rpi_rootfs.sh ${OS_TYPE} ${OS_VERSION} armhf

# add various overlays
COPY overlays/generic overlays/debian \
     overlays/walt-node overlays/rpi overlays/rpi32-uboot \
     overlays/rpi-uboot overlays/rpi-debian overlays/mount.nbfs.armhf \
     overlays/rpi32-debian /rpi_fs/

# add a copy of SD-card boot files
# (needed to allow rpi3+ and later to boot without a SD card)
COPY --from=rpi-boot-files \
            /opt/boot_files/cmdline.txt \
            /opt/boot_files/config.txt \
            /opt/boot_files/config-64.txt \
            /opt/boot_files/u-boot-rpi-3-b.img \
            /opt/boot_files/u-boot-rpi-4-b.img \
            /opt/boot_files/u-boot-rpi-4-b-64b.img \
    /rpi_fs/boot/common-rpi/
# note: on rpi-4-b, the 32-bit kernel (rpi-v7) provided by
# Raspberry Pi OS (trixie) lacks the ethernet driver (bcmgenet). So, like
# Raspberry Pi OS, we use the 64-bit kernel (rpi-v8) on this model
# (with the 32-bit userspace): the firmware loads the 64-bit u-boot
# (see config-64.txt), which loads this kernel.
# when using firmware network boot (boot without a SD card), dtb will be loaded
# directly by firmware, and u-boot should not make a new TFTP request for it.
# the firmware-provided dtb has custom modifications that u-boot cannot apply
# when loading another dtb, thus bypassing this secondary dtb loading preserves
# us from problems.
RUN sed -i -e "s/$/ u-boot:preserve_dtb/" /rpi_fs/boot/common-rpi/cmdline.txt

# Target image
# ------------
FROM --platform=linux/arm/v6 scratch
ARG KERNEL_VERSION

# specify which node models this image can handle
LABEL walt.node.models=rpi-b,rpi-b-plus,rpi-2-b,rpi-3-b,rpi-3-b-plus,rpi-4-b

# specify min walt server version needed
LABEL walt.server.minversion=5

# prepare and run customization
COPY --from=builder /rpi_fs /
# Downloaded packages and package lists are kept in a docker build cache
# mount (see customize-packages.sh).
RUN --mount=type=cache,id=apt-rpi32-debian,target=/tmp/walt-apt-cache,sharing=locked \
    nice /root/customize.sh rpi32 ${KERNEL_VERSION}

# set an entrypoint (handy when debugging)
ENTRYPOINT /bin/sh

# debian is the defaut image for various rpi models
LABEL walt.image.preferred-name=rpi32-default:latest
