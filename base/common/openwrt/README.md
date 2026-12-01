# Files shared by the OpenWrt images

Image `pc-x86-64-openwrt` builds OpenWrt from its git repository, and the
files of this directory allow other OpenWrt images to use the same
procedure. Image `rpi32-chirpstack` (ChirpStack gateway OS, based on
OpenWrt) shares some of these files too.

* `install-build-deps.sh`: installs the debian packages needed by the build.
* `make.sh`: runs a build step of OpenWrt (see the comments inside for how
  build errors are handled).
* `openwrt.config`: OpenWrt configuration shared by the images. The
  configuration of an image is the concatenation of this file and of
  `base/<model>/openwrt/openwrt.config` (target selection and specific
  options). `make defconfig` expands it.
* `kernel-config`: kernel configuration changes shared by the images (NFS
  client and fuse built in the kernel, kernel config exposed at
  `/proc/config.gz`). The kernel configuration changes of an image (file
  `env/kernel-config` of the OpenWrt tree, applied last by OpenWrt, see
  `LINUX_KCONFIG_LIST` in `include/target.mk`) are the concatenation of
  this file and of the `kernel-config` file of the image, if any.
* `rootfs.sh`, `dev-content.tar.gz`, `firewall-walt-zone`: create the
  root filesystem of the image from the one built by OpenWrt, and apply
  the changes needed to run it on a read-only NFS root (see
  `featured/rpi32-chirpstack/README-openwrt-on-nfs.md` and
  `base/pc-x86-64/openwrt/README.md`).

## Updating a kernel configuration

The kernel configuration changes must also list the kernel options they
make visible, otherwise the kernel "oldconfig" step stops and asks for
their value (and the build fails, since it is not interactive). To change
them, open a shell in the builder stage of an image, for instance:
```
$ docker build --build-arg OS_TYPE=openwrt --build-arg OS_VERSION=<version> \
        --target openwrt-builder -t openwrt-builder \
        -f base/pc-x86-64/openwrt/Dockerfile .
$ docker run -it --rm --pull=never openwrt-builder bash
# cd /root/openwrt
# FORCE_UNSAFE_CONFIGURE=1 make kernel_menuconfig CONFIG_TARGET=env
```
This updates `env/kernel-config`, which contains the changes of all the
concatenated files: report the new changes to the appropriate file(s).
