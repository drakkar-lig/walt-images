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

(*) `rpi64-openwrt` has no sshd (dropbear) restriction: its firewall
already rejects the traffic of interfaces other than the walt network one
(see `base/common/openwrt/README.md`).

These images keep the root password locked, since the EEPROM of a VPN node
holds its VPN credentials (no passwordless root login on the serial
console).
