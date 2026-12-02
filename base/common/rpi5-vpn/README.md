# Support of Raspberry Pi 5 WalT VPN nodes (overlay rpi5-vpn)

Raspberry Pi 5 nodes may boot through the WalT VPN (see `vpn-boot.md` in
the WalT documentation). A good part of this procedure lives inside the OS
image; overlay `overlays/rpi5-vpn` holds the files shared by the images
which support it (paths below are relative to the overlay):

* `usr/share/walt-vpn/initramfs/walt-vpn-client`, `walt-vpn-tools`: VPN
  client, run by the initramfs (read the VPN parameters in the bootloader
  EEPROM configuration, establish the SSH tunnel, or check the WalT server
  when the node boots inside a walt network). Both files must be in the
  same directory of the initramfs.
* `usr/share/walt-vpn/tap-wrap.c`: TAP interface of the tunnel, compiled
  at image build time to `/usr/bin/tap-wrap`.
* `usr/bin/walt-vpn-auto-enroll`: enrolls the node on first boot, and
  updates the VPN settings stored in its EEPROM when they change on server
  side (it needs curl, ssh-keygen, ssh-keyscan, rpi-eeprom-config with
  pycryptodomex, rpi-eeprom-update and the EEPROM image of the Pi 5,
  flashrom).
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

Each image provides the rest (how the initramfs runs the VPN client, the
service starting `walt-vpn-auto-enroll`, kernel features):

| image          | initramfs                                     | services (enrollment, sshd) |
|----------------|-----------------------------------------------|-----------------------------|
| `rpi64-debian` | `scripts/walt` (initramfs-tools)              | systemd                     |
| `rpi64-openwrt`| custom (`base/rpi64/openwrt/initramfs`)       | procd (*)                   |
| `rpi64-alpine` | mkinitfs, `/sbin/mount.walt`                  | OpenRC                      |
| `rpi64-chirpstack` | same as `rpi64-openwrt`                   | procd (*)                   |

(*) `rpi64-openwrt` and `rpi64-chirpstack` have no sshd (dropbear) restriction: its firewall
already rejects the traffic of interfaces other than the walt network one
(see `base/common/openwrt/README.md`).

These images keep the root password locked, since the EEPROM of a VPN node
holds its VPN credentials (no passwordless root login on the serial
console).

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
