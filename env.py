
# notes:
# * for image consistency the version of the default kernel package in the
#   repositories identified by ALPINE_VERSION and DEBIAN_VERSION should be
#   the same as KERNEL_VERSION (at least major and minor numbers).
KERNEL_VERSION = "6.1.60"
KERNEL_ARCHIVE = f"https://cdn.kernel.org/pub/linux/kernel/v6.x/linux-{KERNEL_VERSION}.tar.xz"
OS_VERSIONS = {
    'alpine': "3.24.4",
    'debian': "trixie",
    'openwrt': "25.12.6",
    'freebsd': "14.3",
}

# versions of external software installed by some images, passed as
# build arguments to the Dockerfiles which declare them (ARG <name>).
# For instance, k3s-server and k3s-agent images must use the same k3s version.
PINNED_VERSIONS = {
    'K3S_VERSION': "v1.37.2+k3s1",
    'RTKBASE_VERSION': "v2.7.0",
}

LABELS_PER_BOARD_MODEL = {
    'rpi32': { 'short': 'Rpi boards <= 4B', 'long': 'Raspberry Pi models supporting 32bit mode' },
    'rpi64': { 'short': 'Rpi boards >= 3B+', 'long': 'Recent Raspberry Pi models (>= 3B+)' },
    'rpi-b': { 'short': 'Rpi B boards', 'long': 'Raspberry Pi B boards' },
    'rpi-b-plus': { 'short': 'Rpi B+ boards', 'long': 'Raspberry Pi B+ boards' },
    'rpi-2-b': { 'short': 'Rpi 2B boards', 'long': 'Raspberry Pi 2B boards' },
    'rpi-3-b': { 'short': 'Rpi 3B boards', 'long': 'Raspberry Pi 3B boards' },
    'rpi-3-b-plus': { 'short': 'Rpi 3B+ boards', 'long': 'Raspberry Pi 3B+ boards' },
    'rpi-4-b': { 'short': 'Rpi 4B boards', 'long': 'Raspberry Pi 4B boards' },
    'rpi-5-b': { 'short': 'Rpi 5B boards', 'long': 'Raspberry Pi 5B boards' },
    'pc-x86-32': { 'short': '32-bit PC machines', 'long': '32-bit PC machines' },
    'pc-x86-64': { 'short': '64-bit PC machines', 'long': '64-bit PC machines' },
    'nanopi-r5c': { 'short': 'NanoPi R5C', 'long': 'FriendlyElec NanoPi R5C' },
}

DEFAULT_IMAGE_PER_BOARD_MODEL = {
    'rpi-b': 'debian.rpi32',
    'rpi-b-plus': 'debian.rpi32',
    'rpi-2-b': 'debian.rpi32',
    'rpi-3-b': 'debian.rpi32',
    'rpi-3-b-plus': 'debian.rpi64',
    'rpi-4-b': 'debian.rpi64',
    'rpi-5-b': 'debian.rpi64',
    # Since Debian Trixie, 32bit PC is no longer a supported architecture.
    # We don't define a default model here, so the default WALT image
    # for them will remain the Debian bookworm image previously published.
    # 'pc-x86-32': 'debian.pc-x86-32',
    'pc-x86-64': 'debian.pc-x86-64',
    'nanopi-r5c': 'debian.nanopi-r5c',
}

OS_TYPE_LABEL = {
    'default': 'Default',
    'debian': 'Debian OS',
    'alpine': 'Alpine OS',
    'openwrt': 'OpenWRT',
    'freebsd': 'FreeBSD',
}

IMAGE_OVERALL_TEMPLATE = """
![walt logo](https://walt-project.liglab.fr/gricad-gitlab/assets/favicon-72a2cad5025aa931d6ea56c3201d1f18e68a8cd39788c7c80d5b2b82aa5143ef.png)
**WalT** project allows to build **highly configurable platforms for network experiments**.

**Check-out the [website](https://walt-project.liglab.fr) for more info.**

{image_description}

---
![walt animated use case](https://walt-project.liglab.fr/-/wikis/uploads/7a9a9c8e63e320110a9b5b731e72cd74/walt.avif)
"""

BASE_IMAGE_SHORT_DESC_TEMPLATES = {
    'short': "{os_type} WALT image for {board_models}",
    'long': "This image is the {os_type} WalT image for {board_models}."
}

# suffix appended to the short description of some base images
# (Docker Hub limits short descriptions to 100 characters)
BASE_IMAGE_SHORT_DESC_SUFFIXES = {
    'freebsd.pc-x86-64': " (experimental)",
}

# additional notes appended to the long description of some base images
BASE_IMAGE_LONG_DESC_NOTES = {
    'debian.rpi32': """
Note: on Raspberry Pi 4B boards, the 32-bit Raspberry Pi OS kernel lacks
the ethernet driver, so this image boots the 64-bit kernel (package
`linux-image-rpi-v8:arm64`) on these boards, with the same 32-bit (armhf)
userspace. Thus the image declares both armhf and arm64 dpkg
architectures, and apt may list some `:arm64` packages. The apt sources
of Raspbian (`/etc/apt/sources.list.d/raspbian.sources`) are restricted to
armhf, and arm64 packages come from archive.raspberrypi.com.""",
    'alpine.rpi32': """
Note: this armv7 image supports Raspberry Pi models 2B, 3B and 3B+
(see rpi64-alpine for models 3B+, 4B and 5B).""",
    'alpine.rpi64': """
Note: this aarch64 image supports Raspberry Pi models 3B+, 4B and 5B.""",
    'openwrt.rpi32': """
Note: this armv7 image supports Raspberry Pi models 2B, 3B, 3B+ and 4B
(see rpi64-openwrt for models 3B+, 4B and 5B).""",
    'openwrt.rpi64': """
Note: this aarch64 image supports Raspberry Pi models 3B+, 4B and 5B.""",
    'freebsd.pc-x86-64': """
Note: this image is a prototype, and requires a WalT server >= 11.
It was tested mostly on virtual nodes, with the default boot mode
(`network-volatile`). On the WalT server, `walt image shell` and
`walt image build` run its FreeBSD binaries through an emulation layer
(a patched qemu bsd-user), so they are slower than with Linux images.
See `base/pc-x86-64/freebsd/README.md` in the walt-images repository for
details.""",
}

FEATURED_IMAGE_SHORT_DESC_TEMPLATES = {
    'rpi32-sd-update': {
        'short': "WALT image for automatic RPi SD updates",
        'long': """\
This image allows to automatically update the network bootloader and firmware files
stored on the SD card of Raspberry Pi nodes.
It is intended for models up to 3B, which boot from their SD card (models 3B+
and later boot without a SD card)."""
    },
    'rpi32-serial-monitor': {
        'short': "WALT image for monitoring the serial line of another board",
        'long': """\
This image allows to use a Raspberry Pi node to log or view in realtime
the serial line output of another Raspberry Pi board. (Serial line pins
of those two boards must be bridged together.)"""
    },
    'pc-x86-64-k3s-server': {
        'short': "WALT image for turning a pc-x86-64 node into a Kubernetes server",
        'long': """\
This image allows to turn pc-x86-64 node into a single-node Kubernetes (k3s) cluster.
(See "pc-x86-64-k3s-agent" for adding more k3s nodes to this cluster.)

The node must be named `k3s-server` (agents connect to `k3s-server.walt`).
k3s needs its data (`/var/lib/rancher`) on local storage, so the node must
use an hybrid boot mode, which requires a local disk with an ext4 partition
(see `walt help show boot-modes`). For instance, with a virtual node:
```
$ walt node create k3s-server
$ walt node config k3s-server netsetup=NAT boot.mode=hybrid-volatile \\
        disks=8G[template=swap],16G[template=ext4]
$ walt image clone hub:waltplatform/pc-x86-64-k3s-server k3s-server
$ walt node boot k3s-server k3s-server
```
(`netsetup=NAT` allows k3s to download container images from the Internet.)"""
    },
    'pc-x86-64-k3s-agent': {
        'short': "WALT image for turning a pc-x86-64 node into a Kubernetes node",
        'long': """\
This image allows to add a k3s node to a cluster.
(See also "pc-x86-64-k3s-server".)

The agent joins the cluster of the node named `k3s-server`.
Like the server, it needs `netsetup=NAT` and an hybrid boot mode (thus a
local disk with an ext4 partition). For instance, with a virtual node:
```
$ walt node create k3s-agent-1
$ walt node config k3s-agent-1 netsetup=NAT boot.mode=hybrid-volatile \\
        disks=8G[template=swap],16G[template=ext4]
$ walt image clone hub:waltplatform/pc-x86-64-k3s-agent k3s-agent
$ walt node boot k3s-agent-1 k3s-agent
```"""
    },
    'rpi32-rtk-base': {
        'short': "WALT image with RTKBase GPS software for raspberry pi boards",
        'long': """\
This walt Raspberry Pi image embeds RTKBase frontend and scripts for
managing U-Blox ZED-F9P Gnss Receiver."""
    },
    'rpi32-chirpstack': {
        'short': "WALT image for Chirpstack Gateway OS on raspberry pi boards",
        'long': """\
This walt image allows to boot a Raspberry Pi node with Chirpstack Gateway OS."""
    },
    'rpi64-chirpstack': {
        'short': "WALT image for Chirpstack Gateway OS on raspberry pi 5 boards",
        'long': """\
This walt image allows to boot a Raspberry Pi 5 node with Chirpstack Gateway OS
(64-bit). It supports WalT VPN nodes. For other Raspberry Pi models, use
image `rpi32-chirpstack`."""
    }
}

