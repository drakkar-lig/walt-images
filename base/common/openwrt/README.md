# Files shared by the OpenWrt images

Images `pc-x86-64-openwrt`, `rpi32-openwrt` and `rpi64-openwrt` build OpenWrt
from its git repository, with the same procedure. Image
`rpi32-chirpstack` (ChirpStack gateway OS, based on OpenWrt) shares some
of these files too, including the root filesystem and boot files
procedure of `rpi32-openwrt`.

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
  this file, of `rpi/kernel-config` for Raspberry Pi images, and of the
  `kernel-config` file of the image, if any.
* `rootfs.sh`, `dev-content.tar.gz`, `firewall-walt-zone`: create the
  root filesystem of the image from the one built by OpenWrt, and apply
  the changes needed to run it on a read-only NFS root (see
  `featured/rpi32-chirpstack/README-openwrt-on-nfs.md` and
  `base/pc-x86-64/openwrt/README.md`).
* `ccache.config`: enables ccache (see below).
* `clean-build-tree.sh`: run after `make world`, it removes the build
  trees we no longer need, so that the docker build cache stays small.
* `rpi/`: files shared by the Raspberry Pi images (see below).

## Build cache and ccache

The images build openwrt with ccache (`ccache.config`): the compiler cache
is a docker build cache mount (`RUN --mount=type=cache,id=openwrt-ccache`
on the `tools/compile`, `toolchain/compile` and `world` steps), shared by
all the openwrt images, and limited to 20GB (`CCACHE_MAXSIZE`). When a
step has to run again, e.g. `make world` after a configuration change,
most objects come from this cache: with `rpi64-openwrt`, after a kernel
option change, `make world` took 7.5 minutes instead of 12.8 (98% of the
compilations were cache hits; the rest of the time is spent linking,
running configure scripts, packaging, etc.). The `world` step prints the
cache statistics.

Note that objects are only shared between builds with the same compiler
(openwrt version, target, CPU options), i.e. mostly between rebuilds of
the same image, and for host tools (built with the host compiler).

The docker build cache garbage collector must keep this cache mount: its
default policy removes cache mounts unused for 48 hours, and a
`keepStorage` rule applies to the total size of the build cache (not only
to the records matched by its filter). On the build host, we use this
`/etc/docker/daemon.json`:
```
{
  "builder": {
    "gc": {
      "enabled": true,
      "policy": [
        { "keepStorage": "10GB", "filter": ["type=exec.cachemount", "unused-for=720h"] },
        { "keepStorage": "100GB" }
      ]
    }
  }
}
```
(cache mounts are removed when unused for 30 days; then the least
recently used records are removed when the build cache exceeds 100GB.)

## Updating a kernel configuration

The kernel configuration changes must also list the kernel options they
make visible, otherwise the kernel "oldconfig" step stops and asks for
their value (and the build fails, since it is not interactive). To change
them, open a shell in the builder stage of an image, for instance:
```
$ docker build --build-arg OS_TYPE=openwrt --build-arg OS_VERSION=<version> \
        --build-arg KEEP_BUILD_DIR=1 \
        --target openwrt-builder -t openwrt-builder \
        -f base/rpi64/openwrt/Dockerfile .
$ docker run -it --rm --pull=never openwrt-builder bash
# cd /root/openwrt
# FORCE_UNSAFE_CONFIGURE=1 make kernel_menuconfig CONFIG_TARGET=env
```
This updates `env/kernel-config`, which contains the changes of all the
concatenated files: report the new changes to the appropriate file(s).
(`KEEP_BUILD_DIR=1` keeps the build trees, which `clean-build-tree.sh`
removes after `make world` otherwise. This option reruns `make world`.
Remove image `openwrt-builder` when you are done: it is large.)

## Raspberry Pi images

OpenWrt builds Raspberry Pi images from 5 subtargets of target `bcm27xx`:

| subtarget | userspace          | models                   |
|-----------|--------------------|--------------------------|
| bcm2708   | armv6 (arm1176)    | Pi 1 (A, B, B+), Zero    |
| bcm2709   | armv7 (cortex-a7)  | Pi 2B, 3B, 3B+, 4B (32 bit) |
| bcm2710   | aarch64 (cortex-a53) | Pi 3B, 3B+, Zero 2     |
| bcm2711   | aarch64 (cortex-a72) | Pi 4B, 400, CM4        |
| bcm2712   | aarch64 (cortex-a76) | Pi 5, 500, CM5         |

* `rpi32-openwrt` is built with subtarget bcm2709, for models 2B, 3B, 3B+
  and 4B. Its kernel includes the ethernet drivers of all these models.
  The Pi 1 models (B, B+) are not supported: they would need an armv6
  userspace and another kernel (subtarget bcm2708), whose modules would
  conflict with the ones of the bcm2709 kernel.
* `rpi64-openwrt` is built with subtarget bcm2710, for models 3B+, 4B and
  5B: the cortex-a53 userspace (armv8.0) also runs on the cpus of the Pi 4
  and Pi 5, and `base/rpi64/openwrt/kernel-config` enables the options of
  subtargets bcm2711 and bcm2712 (ethernet drivers, PCIe and RP1
  controllers...) which bcm2710 does not enable. Like the kernel8.img of
  Raspberry Pi OS, this kernel uses 4K pages, which the Pi 5 supports.

`rpi/install-boot-files.sh` copies the kernel, the device trees of all
models and the firmware files to `/boot`, and the model directories
`/boot/rpi-<model>/` refer to them (see overlays `rpi32-openwrt` and
`rpi64-openwrt`).

`rpi32-openwrt` boots like `rpi32-debian` and `rpi32-alpine`: on all
models, the firmware starts the WalT u-boot, which runs the script
`/boot/common-rpi/start.uboot` of the image. Thus this script is the single
place for adapting the boot procedure (e.g., adding a kernel parameter, see
`/boot/common-rpi/u-boot-scripts/compute-bootargs.sh`).
Models 2B and 3B boot u-boot from their SD card. Models 3B+ and 4B boot
without a SD card: their firmware loads `config.txt`, the device tree and
u-boot from `/boot/rpi-<model>/` using TFTP (the 4B uses the 32-bit u-boot,
since the kernel is a 32-bit one). These u-boot binaries and `config.txt`
come from walt-node-boot (see README.md at the root of the repository).
The files `start.uboot` and `fit.uboot` (FIT image containing the kernel,
the initramfs and the device trees) are generated at build time by the
scripts of overlays `rpi-uboot` and `rpi32-uboot`. These scripts pass the
kernel parameters `ip=<static-config> root=/dev/nfs nfsroot=...`, so the
kernel mounts the NFS root by itself (kernel options `CONFIG_IP_PNP` and
`CONFIG_ROOT_NFS`, see `rpi/kernel-config` and `rpi/openwrt.config`).
They also always pass an initramfs to the kernel: we provide an empty one,
so the kernel finds no `/init` in it and mounts the NFS root. Since
u-boot's `bootz` command needs a compressed kernel image, the build of
`rpi32-openwrt` generates a `zImage` in addition to the `Image` usually
generated by target bcm27xx.

`rpi32-chirpstack` (also built with subtarget bcm2709) boots the same
way, and supports the same models.

`rpi64-openwrt` boots like `rpi64-debian` and `rpi64-alpine`: the firmware
of models 3B+, 4B and 5B loads the files of `/boot/rpi-<model>/` using TFTP
(`config.txt`, `cmdline.txt`, the device tree, the kernel and the
initramfs), and boots the kernel directly, without u-boot. The kernel
parameters are in `/boot/common-rpi/cmdline.txt` (`root=/dev/nfs
nfsroot=...`).

### WalT VPN support (rpi64-openwrt)

Raspberry Pi 5 nodes may be WalT VPN nodes (see `vpn-boot.md` in the WalT
documentation). `rpi64-openwrt` supports them like `rpi64-debian`, with the
VPN scripts of overlay `rpi5-vpn`, shared by these images (see
`base/common/rpi5-vpn/README.md`):
* The initramfs (`/boot/initramfs-walt`, generated at build time by
  `base/rpi64/openwrt/initramfs/make-initramfs.sh`) configures the network
  using DHCP, establishes the VPN tunnel if relevant, mounts the NFS root
  and starts `walt-init` (see `base/rpi64/openwrt/initramfs/init`). On
  other models, and on Raspberry Pi 5 nodes which are not VPN nodes, it
  just mounts the NFS root.
* The service `/etc/init.d/walt-vpn-auto-enroll` runs
  `/bin/walt-vpn-auto-enroll` (overridden by WalT servers v11 and later), which
  enrolls the node in the VPN on first boot, and updates the VPN settings
  stored in its EEPROM when they change on server side.
* `/boot/update-boot-files.sh` generates `/boot/rpi-5-b/boot.img`, the FAT
  image downloaded by VPN nodes over HTTP. It must be run again after
  modifying the boot files (see `/boot/common-rpi/IMPORTANT.md`).
* The kernel includes the TAP driver of the tunnel and the drivers needed
  to read the bootloader configuration and to flash the EEPROM (see
  `base/rpi64/openwrt/kernel-config`); `openwrt-vpn.config` adds the
  packages needed (openssh client, curl, rpi-eeprom tools, flashrom...).
* The root password is locked: the EEPROM of a VPN node holds its VPN
  credentials. Thus there is no root login on the serial console or in
  LuCI until a password is set (e.g. with `passwd` in `walt node shell`
  or `walt image shell`). The walt server still connects using its ssh
  key.
* Network services (LuCI, ssh) are only reachable from the walt network:
  the firewall zone `walt` only contains the network device used to reach
  the walt server, i.e. the tunnel interface `walt-vpn` on VPN nodes (see
  `/etc/init.d/walt-net`). Other interfaces (including the physical
  interface used by the tunnel, or a USB network adapter) are in no zone,
  so the default input policy of the firewall rejects their traffic.
