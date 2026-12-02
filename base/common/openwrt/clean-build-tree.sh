#!/bin/sh
# Remove the parts of the openwrt tree we no longer need after a successful
# "make world", in the same Dockerfile step (RUN), so that they are not
# stored in the docker build cache: build_dir/ holds the build trees of all
# packages (e.g., about 42GB for chirpstack), and docker never reuses it
# (when an earlier step changes, "make world" restarts from the tree of
# the previous step anyway).
# We keep what the next steps of the Dockerfiles use:
# - bin/targets/ (rootfs archive, kernel of pc-x86-64);
# - staging_dir/ (toolchain, used to compile tap-wrap);
# - build_dir/target-*/linux-*/ (kernel image and firmware files of the
#   Raspberry Pi images, see rpi/install-boot-files.sh), but only the
#   device trees of its kernel source tree;
# - build_dir/target-*/root-*/ (target root filesystem, used to create
#   the initramfs of pc-x86-64-openwrt, see create_initramfs.sh there).
#
# This script does nothing if the build failed (file .error_detected, see
# make.sh), or if KEEP_BUILD_DIR=1 (e.g., to run "make kernel_menuconfig"
# in a container of the build stage):
# $ docker build --build-arg KEEP_BUILD_DIR=1 --target <stage> ...
#
# usage: clean-build-tree.sh (to be run in the openwrt tree)
set -e
if [ -f .error_detected ] || [ "$KEEP_BUILD_DIR" = "1" ]
then
    exit 0
fi
for kdir in build_dir/target-*/linux-*
do
    [ -d "$kdir" ] || continue
    for ldir in "$kdir"/linux-[0-9]*
    do
        [ -d "$ldir" ] || continue
        mv "$ldir" "$ldir.full"
        mkdir -p "$ldir/arch"
        for dts in "$ldir.full"/arch/*/boot/dts
        do
            [ -d "$dts" ] || continue
            arch="$(basename "$(dirname "$(dirname "$dts")")")"
            mkdir -p "$ldir/arch/$arch/boot"
            mv "$dts" "$ldir/arch/$arch/boot/"
        done
        rm -rf "$ldir.full"
    done
    mv "$kdir" "build_dir/keep.$(basename "$(dirname "$kdir")").$(basename "$kdir")"
done
for rdir in build_dir/target-*/root-*
do
    [ -d "$rdir" ] || continue
    mv "$rdir" "build_dir/keep.$(basename "$(dirname "$rdir")").$(basename "$rdir")"
done
for d in build_dir/*
do
    case "$(basename "$d")" in
        keep.*) ;;
        *) rm -rf "$d" ;;
    esac
done
for d in build_dir/keep.*
do
    [ -d "$d" ] || continue
    name="${d#build_dir/keep.}"
    mkdir -p "build_dir/${name%%.*}"
    mv "$d" "build_dir/${name%%.*}/${name#*.}"
done
rm -rf dl tmp logs
