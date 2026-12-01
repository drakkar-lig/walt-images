# pc-x86-64 OpenWrt image

## Build files

Most build files are shared with the other OpenWrt images, see
`base/common/openwrt/README.md`. The ones specific to this image are:

* `build-files/openwrt.config`: changes compared to the default OpenWrt
  configuration (target selection, no grub), appended to
  `base/common/openwrt/openwrt.config`.
* `build-files/kernel-config`: changes to the default kernel configuration
  of the target, appended to `base/common/openwrt/kernel-config`: CPU
  microcode late loading is disabled (we do not want the CPU microcode
  to be updated at runtime on experimentation nodes).

See `base/common/openwrt/README.md` for how to update the kernel
configuration.

## Network root filesystem and walt-net interface

The initramfs (`initrd_skeleton/`, `create_initramfs.sh`) loads the network
drivers commonly found on PCs, configures the boot interface and mounts the
root filesystem over NFS (retrying while the link comes up).

This interface must never be reconfigured afterwards, otherwise the root
filesystem would be lost. Since netifd resets the link of any interface it
manages, the walt-net interface is not declared in `/etc/config/network`.
Instead, `/etc/init.d/walt-net` detects it at bootup and attaches it to the
firewall zone `walt`, which accepts all traffic (the node must remain
reachable by the server). Consequently, dnsmasq cannot serve DHCP on walt-net.
