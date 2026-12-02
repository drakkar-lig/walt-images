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

Each image provides the rest (how the initramfs runs the VPN client, the
service starting `walt-vpn-auto-enroll`, kernel features):

| image          | initramfs                                     | enrollment service |
|----------------|-----------------------------------------------|--------------------|
| `rpi64-debian` | `scripts/walt` (initramfs-tools)              | systemd            |
| `rpi64-openwrt`| custom (`base/rpi64/openwrt/initramfs`)       | procd              |
| `rpi64-alpine` | mkinitfs, `/sbin/mount.walt`                  | OpenRC             |

These images keep the root password locked, since the EEPROM of a VPN node
holds its VPN credentials (no passwordless root login on the serial
console).
