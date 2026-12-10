# arguments needed in FROM statements
ARG OS_TYPE
ARG OS_VERSION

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
RUN nice /root/populate_rpi_rootfs.sh ${OS_TYPE} ${OS_VERSION} arm64


# Target image
# ------------
FROM --platform=linux/arm64 scratch
ARG KERNEL_VERSION

# specify which node models this image can handle
LABEL walt.node.models=rpi-3-b-plus,rpi-4-b,rpi-5-b

# specify min walt server version needed
LABEL walt.server.minversion=5

# prepare and run customization
COPY --from=builder /rpi_fs /
# 1. debootstrap's second stage and installation of the packages: this
# long step does not depend on the overlays, so it stays in the docker
# build cache when they change (see customize-packages.sh). It only needs
# the bootstrap signing key of archive.raspberrypi.com.
# Downloaded packages and package lists are kept in a docker build cache
# mount (see customize-packages.sh).
COPY overlays/rpi-debian/etc/apt/trusted.gpg.d/raspberrypi-archive-bootstrap.asc \
     /etc/apt/trusted.gpg.d/
COPY overlays/debian/root/customize-packages.sh /root/
RUN --mount=type=cache,id=apt-rpi64-debian,target=/tmp/walt-apt-cache,sharing=locked \
    nice /root/customize-packages.sh rpi64
# 2. add various overlays, and customize the image
COPY overlays/generic overlays/debian \
     overlays/walt-node overlays/rpi \
     overlays/rpi-debian overlays/nbfs-dkms \
     overlays/rpi5-vpn overlays/sshd-walt-only overlays/rpi64-debian \
     overlays/spec-nbfs /
RUN --mount=type=cache,id=apt-rpi64-debian,target=/tmp/walt-apt-cache,sharing=locked \
    nice /root/customize.sh rpi64 ${KERNEL_VERSION}

# set an entrypoint (handy when debugging)
ENTRYPOINT /bin/sh

# debian is the defaut image for various rpi models
LABEL walt.image.preferred-name=rpi64-default:latest

# optional VPN features of the boot procedure, for Raspberry Pi 5 VPN nodes
# (sd-cache: the initramfs manages the SD card cache of the boot files;
# wifi-boot: the initramfs can connect over Wi-Fi; see
# base/common/rpi5-vpn/README.md)
LABEL walt.vpn.features=sd-cache,wifi-boot
