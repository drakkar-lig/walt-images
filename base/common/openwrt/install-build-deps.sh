#!/bin/sh
# Install the debian packages needed to build OpenWrt
# (mostly based on
# https://github.com/chirpstack/chirpstack-gateway-os/blob/master/Dockerfile-devel)
# plus u-boot-tools and device-tree-compiler, needed to generate the
# u-boot files of rpi images (see rpi/install-boot-files.sh).
set -e
apt-get update
apt-get install -y \
        build-essential ca-certificates clang flex bison g++ gawk \
        gcc-multilib g++-multilib gettext git libncurses5-dev libssl-dev \
        python3 python3-setuptools rsync unzip zlib1g-dev file wget \
        quilt vim curl cpio zstd u-boot-tools device-tree-compiler
rm -rf /var/lib/apt/lists /var/cache/apt
