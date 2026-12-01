#!/bin/sh
# Usage: update-boot-img.sh <boot-img-file>
#
# (Re)generate <boot-img-file> in the current directory (which should
# be /boot/rpi-5-b): a FAT filesystem image containing the files of this
# directory, used by the HTTP boot of VPN nodes (see the WalT
# documentation, vpn-boot.md).
# Files boot*.img are not included, and neither are directories (e.g.,
# "overlays").
set -e

img="$1"
files="$(ls -1 | grep -v '^boot.*\.img$')"

# size of the files plus a margin of 2MB for the FAT filesystem
kb="$(du -L -s -k $files | awk '{ total += $1 } END { print total }')"
megas=$((kb / 1024 + 3))

echo "Generating $PWD/$img"
rm -f "$img"
dd count=0 seek=$megas bs=1M of="$img" 2>/dev/null
mkfs_vfat="$(command -v mkfs.vfat || command -v mkfs.fat)"
"$mkfs_vfat" -n WALT_VPN "$img" >/dev/null
for f in $files
do
    [ -d "$f" ] || mcopy -o -i "$img" "$f" ::
done
