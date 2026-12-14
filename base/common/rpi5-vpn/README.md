# Support of Raspberry Pi 5 WalT VPN nodes (overlay rpi5-vpn)

Raspberry Pi 5 nodes may boot through the WalT VPN (see `vpn-boot.md` in
the WalT documentation). A good part of this procedure lives inside the OS
image; overlay `overlays/rpi5-vpn` holds the files shared by the images
which support it (paths below are relative to the overlay):

* `usr/share/walt-vpn/initramfs/`: the network setup of VPN nodes in the
  initramfs, common to the images. These files must be in the same
  directory of the initramfs:
  * `walt-vpn-tools`: the functions the init script of each image calls
    (`walt_vpn_wifi_link`, `walt_vpn_wifi_setup`, `walt_vpn_setup`):
    network setup over Wi-Fi (see below), check of the WalT server when
    the node boots inside a walt network, DHCP lease renewal, VPN tunnel,
    SD card cache of the boot files (`walt_vpn_sd_cache`, see below);
  * `walt-vpn-client`: VPN client (reads the VPN parameters in the
    bootloader EEPROM configuration, establishes the SSH tunnel, or
    checks the WalT server);
  * `walt-vpn-udhcpc.script`: script of the DHCP client of busybox
    (`udhcpc`), which saves the lease parameters in
    `/run/net-<interface>.conf`;
  * `walt-vpn-os`, provided by each image (see below): the functions
    which differ between OS (currently only `walt_os_log`), and the
    directory of these scripts (`WALT_VPN_SCRIPTS`). The init script
    sources it, and it sources `walt-vpn-tools`.
* `usr/share/walt-vpn/tap-wrap.c`: TAP interface of the tunnel, compiled
  at image build time to `/usr/bin/tap-wrap`.
* `usr/bin/walt-vpn-auto-enroll`: enrolls the node on first boot, and
  updates the VPN settings stored in its EEPROM when they change on server
  side (it needs curl, ssh-keygen, ssh-keyscan, rpi-eeprom-config with
  pycryptodomex, rpi-eeprom-update and the EEPROM image of the Pi 5,
  flashrom). The services of the images run `/bin/walt-vpn-auto-enroll`
  (on debian, `/bin` is `/usr/bin`; the other images move the script to
  `/bin` at build time). This script may come from two places:
  * WalT servers v11 and later install their own version there when they
    mount the image (see `server/walt/server/mount/` in
    walt-python-packages), so that it always matches their HTTP API; it
    replaces the one of the image;
  * WalT v10 servers do not install it, so supporting them **requires**
    the image to embed its own version: this file. It must remain
    compatible with the HTTP API of WalT v10, so do not modify it (it is
    the script of `waltplatform/rpi64-debian:trixie`, plus a comment at
    the top); the server's version is the one that evolves. An image
    without this embedded version **must** specify
    `LABEL walt.server.minversion="11"` (or higher). Note that
    `rpi64-debian` is the default image of Raspberry Pi 5 nodes, also for
    WalT v10 servers.
* `usr/share/walt-vpn/update-boot-img.sh`: generates the FAT image
  `/boot/rpi-5-b/boot.img` (HTTP boot) from the files of `/boot/rpi-5-b`
  (it needs mtools and mkfs.vfat). It is called by `/boot/update-boot-files.sh`
  of each image.

Overlay `sshd-walt-only` (images with OpenSSH: `rpi64-debian`,
`rpi64-alpine`) restricts sshd to the walt network address of the node
(and to the loopback address): on a VPN node in a public location, it does
not listen on other network interfaces (the physical interface used by the
tunnel, or a USB network adapter plugged in by someone). Each image runs
`/usr/sbin/walt-sshd-listen-address` at boot, before sshd.

Each image provides the rest (its `walt-vpn-os`, the init script calling
the functions of `walt-vpn-tools` and the content of the initramfs, the
service starting `walt-vpn-auto-enroll`, kernel features):

| image          | initramfs (init script; `walt-vpn-os`)        | services (enrollment, sshd) |
|----------------|-----------------------------------------------|-----------------------------|
| `rpi64-debian` | initramfs-tools: `scripts/walt` (overlay `debian`); overlay `rpi64-debian` | systemd |
| `rpi64-openwrt`| custom: `base/rpi64/openwrt/initramfs`        | procd (*)                   |
| `rpi64-alpine` | mkinitfs: `/sbin/mount.walt` (overlay `alpine`); overlay `rpi64-alpine` | OpenRC |
| `rpi64-chirpstack` | same as `rpi64-openwrt`                   | procd (*)                   |

(*) `rpi64-openwrt` and `rpi64-chirpstack` have no sshd (dropbear) restriction: its firewall
already rejects the traffic of interfaces other than the walt network one
(see `base/common/openwrt/README.md`).

These images keep the root password locked, since the EEPROM of a VPN node
holds its VPN credentials (no passwordless root login on the serial
console).

## SD card cache of the boot files

The enrollment script sets `SIGNED_BOOT=1` and `BOOT_ORDER=0xf71` (SD
card, then HTTP boot) in the EEPROM: the firmware boots `boot.img` and
`boot.sig` from the SD card if their signature is valid (checked with the
public key stored in the EEPROM), and HTTP-boots otherwise. Only a FAT
card holding the file `WALT-VPN-BOOT-CACHE.txt` is used (walt-node-boot
archive `rpi-5-vpn-sd-cache.tar.gz`).

Images supporting this cache declare it with
`LABEL walt.vpn.features=sd-cache`, at the end of their `Dockerfile`
(see `vpn-boot.md`, section 6, in the WalT documentation). When it
mounts an image, the server writes these features in
`boot/rpi-5-b/walt-vpn-features`, served with the boot files. The card
only receives the boot files of images having this feature: the
initramfs of another image would not manage the card, so the node would
keep booting this image, even after a change of image.

Once the node is in the WalT network, the initramfs calls
`walt_vpn_sd_cache`, which downloads the server's current `boot.sig`
(`http://<server-ip>/<HTTP_PATH>/boot.sig`, with the server IP given by
DHCP; the first line of a `boot.sig` file is the sha256 of its
`boot.img`), then:
* if the node booted from the card
  (`/proc/device-tree/chosen/bootloader/boot-mode` is 1), and the first
  line of the card's `boot.sig` differs from the one of the server's
  `boot.sig`, the node was directed to another image. If this image has
  the feature `sd-cache`, it downloads its `boot.img`, checks its sha256,
  replaces the files of the card and reboots from the card. Otherwise, it
  removes `boot.img` and `boot.sig` from the card and reboots, and the
  firmware HTTP-boots the right image;
* if the node booted over HTTP (`boot-mode` 7), the card has no valid
  copy: if the image has the feature `sd-cache`, it downloads `boot.img`,
  checks its sha256 and writes both files to the card.

So a change of image downloads `boot.img` once, and other boots only
download `boot.sig`. If the node booted from the card and a download
fails, it keeps the files of the card and reboots to retry: the card may
be the only way to boot (e.g. over a network the firmware cannot
HTTP-boot from), and the server or network should be back soon. Other
failures (no card, failed copy after an HTTP boot...) are logged, and
the node continues booting.
The initramfs needs `hexdump`, `sha256sum`, `wget` or `curl`, and the SD
card and FAT drivers.

## VPN over Wi-Fi

A node with `WALT_VPN_LINK=wifi` in its EEPROM (node setting
`vpn.link=wifi`, see `vpn-boot.md`, section 5) boots from the SD card
(the firmware cannot HTTP-boot over Wi-Fi), and its initramfs only uses
Wi-Fi: `walt_vpn_wifi_start` loads the driver (`modprobe brcmfmac`),
starts `wpa_supplicant` with the SSID and WPA key of the EEPROM
(`WALT_VPN_WIFI_SSID`, `WALT_VPN_WIFI_PSK`, in hexadecimal), then the
DHCP client (see below). The OS must not reconfigure `wlan0` (on
OpenWrt, the default wifi-iface of `/etc/config/wireless` is disabled;
`rpi64-chirpstack`, which enables its own Wi-Fi access point, disables
the radio when `wlan0` is already up).

Over Wi-Fi, the SD card is never emptied: the image to boot must also
have the feature `wifi-boot`, otherwise the node keeps the card and
retries later.

With `WALT_VPN_FALLBACK=ethernet` (node setting
`vpn.fallback=ethernet`, for tests with the ethernet cable
connected), `walt_vpn_sd_fallback_arm` renames `boot.sig` of the card
before the Wi-Fi setup, if `eth0` has a carrier (cable connected), and
`walt_vpn_sd_cache_update` renames it back once the VPN is set up: if
the boot fails meanwhile, the next boot is an HTTP boot over ethernet,
and after an HTTP boot, `walt_vpn_wifi_link` selects ethernet.

The DHCP lease of the physical link (ethernet or Wi-Fi) of a VPN node
outside the WalT network must be renewed while the node runs:
`walt_vpn_dhcp_start` starts `udhcpc`, which keeps running (a renewal
keeping the same address does not reconfigure the interface). Like
`wpa_supplicant`, it keeps running after the switch to the OS, so both
run in the mini rootfs in RAM shared with the ssh client of the tunnel
(`/run/walt-vpn-rootfs`, see `walt-vpn-tools`). Over ethernet, the init
script first configures the interface its own way (e.g. `ipconfig` on
debian), which tells whether the node is in the WalT network; outside,
`walt_vpn_setup` then starts `walt_vpn_dhcp_start`, requesting the same
address, before establishing the tunnel.

Images supporting the VPN over Wi-Fi declare `wifi-boot` in
`walt.vpn.features` (`rpi64-debian`, `rpi64-openwrt`, `rpi64-alpine`,
`rpi64-chirpstack`): their initramfs includes `wpa_supplicant`, the
brcmfmac modules, the firmware of the Wi-Fi chip and the regulatory
database (`regulatory.db`; see `hooks/walt` of overlay `debian`,
`base/rpi64/openwrt/initramfs/make-initramfs.sh`, and the mkinitfs
features in `customize.sh` of overlay `alpine`). On debian, the
initramfs blocks the automatic loading of the driver, so that the
network setup of nodes using ethernet does not wait for `wlan0`.

## Kernel of `rpi64-debian` on the Raspberry Pi 5

`rpi64-debian` boots the Raspberry Pi 5 with the same kernel as the
Raspberry Pi 4 (`kernel8.img`, flavor `rpi-v8`, 4 KiB memory pages), not
with the Raspberry Pi 5 kernel (`kernel_2712.img`, flavor `rpi-2712`,
16 KiB pages): the nbfs protocol uses 4 KiB pages, and the nbfs kernel
client does not support other page sizes yet. The Raspberry Pi 5 is the
model of VPN nodes, and nbfs was designed to work better than NFS on the
VPN link. (Raspberry Pi OS supports this kernel on the Raspberry Pi 5; it
includes the drivers needed here: RP1, ethernet, nvmem-rmem, tun, SPI.)
The `rpi-2712` kernel is not installed (this saves a DKMS build of nbfs
and an initramfs generation, both run under emulation when building the
image). Once nbfs supports 16 KiB pages, `linux-image-rpi-2712` and
`linux-headers-rpi-2712` may be added again in
`overlays/debian/root/customize.sh`, and links `boot/rpi-5-b/kernel` and
`boot/rpi-5-b/initrd` (and file `kernel.extension`) may target it again.
`rpi64-alpine` and `rpi64-openwrt` kernels use 4 KiB pages on all models.
