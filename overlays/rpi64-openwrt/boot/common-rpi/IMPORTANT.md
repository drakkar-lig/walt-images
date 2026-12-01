# IMPORTANT: regenerate boot.img after modifying the boot files

Raspberry Pi 5 nodes enrolled in the WalT VPN boot over HTTP: their
firmware downloads `/boot/rpi-5-b/boot.img`, a FAT filesystem image which
contains a copy of the files of directory `/boot/rpi-5-b/` (`config.txt`,
`cmdline.txt`, kernel, initramfs, device trees).

Thus, if you modify one of these files (e.g., add a kernel parameter in
`/boot/common-rpi/cmdline.txt`), run:
```
/boot/update-boot-files.sh
```
This regenerates `/boot/rpi-5-b/boot.img`. (The WalT server signs it
when it mounts the image.)

Other models (and Raspberry Pi 5 nodes which are not VPN nodes) load
these files directly using TFTP, so they are not affected.
