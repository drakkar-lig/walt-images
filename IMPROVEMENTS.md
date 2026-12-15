# walt-images: possible improvements

Notes collected while migrating the images to Debian trixie (branch `trixie`).
Ordered roughly by priority.

## 1. Integrate walt-node-boot into the build

**Done** (commit "Integrate walt-node-boot as a git submodule for rpi boot
files", walt-node-boot fixes pushed to its master up to "rpi: pin the
rpi-eeprom repository commit").

**Problem.** Three Dockerfiles take boot files from the intermediate
image `waltplatform/rpi-boot-builder` that walt-node-boot produces:

- `base/rpi32/debian/Dockerfile`
- `base/rpi32/alpine/Dockerfile`
- `featured/rpi32-sd-update/Dockerfile`

These boot files are U-Boot binaries, `config*.txt` and firmware files. Since
`COPY --from=` only reads an image, the build silently uses whatever is in the
local Docker cache, or else whatever is on Docker Hub. The Docker Hub version
dates from 2022: its 32-bit U-Boot runs `distro_bootcmd`, not the WalT
bootcmd, and it has no 64-bit U-Boot. Nothing records which walt-node-boot
commit the binaries come from.

**Proposal.**

- Add walt-node-boot as a git submodule, for example at `walt-node-boot/`. It
  pins the commit, and updating the boot binaries becomes a reviewable
  submodule bump.
- Tag the builder image with the submodule commit:
  `waltplatform/rpi-boot-builder:<short-sha>`. Before building an image that
  needs it, `build.py` (or the Makefile) checks whether this tag exists
  locally. If not, it tries `docker pull`, and if that fails it builds the
  image from `walt-node-boot/rpi`. That build takes several minutes, mostly
  compiling U-Boot, but only happens once per submodule bump.
- Pass the tag to the Dockerfiles through a build argument, and point
  `COPY --from` at an alias stage:
  ```dockerfile
  ARG RPI_BOOT_BUILDER=waltplatform/rpi-boot-builder:latest
  FROM ${RPI_BOOT_BUILDER} AS rpi-boot-files
  ...
  COPY --from=rpi-boot-files /opt/boot_files/... ...
  ```
  This avoids picking up an unrelated `:latest` by accident.
- Optionally, publish the tagged builder image on Docker Hub when releasing,
  so that most builds can pull it instead of compiling U-Boot.

**Fixes needed in walt-node-boot first.** These are currently only in a
scratch clone.

- `rpi/Dockerfile`: `FROM debian:bullseye` fails because bullseye-security
  now returns 404 (LTS ended). Move to `debian:bookworm` (or trixie) and
  replace `python` with `python3`.
- The 32-bit U-Boot tarball comes from `ftp.denx.de`, which may be
  unreachable. Use the GitHub archive instead:
  `https://github.com/u-boot/u-boot/archive/refs/tags/v2023.10.tar.gz`,
  downloaded with `wget -O u-boot.tar.gz` and followed by
  `mv u-boot-* u-boot`.

## 2. Test the rpi32-debian boot on all Raspberry Pi models

**Done**: the 3B+ was tested with `tests/smoke.sh` on 2026-11-13.

The Pi 4/400 now boots the arm64 `linux-image-rpi-v8` kernel through the
64-bit U-Boot (`config-64.txt`, `booti`), with the armhf userland. This was
tested on a Pi 4B, together with a non-regression test on a Pi 2B. A 3B+
still needs a non-regression test.

If the kernel grows, check the U-Boot load addresses in
`set-fetch-addresses.sh`. The kernel is at 0x80000 and the ramdisk at
0x2700000, which leaves about 38 MiB for the unpacked kernel; the current
rpi-v8 kernel is 25.6 MiB.

## 3. Other rpi32 images on Pi 4

- `rpi32-alpine`: **done** with the Alpine upgrade (commits "alpine: upgrade
  to 3.24.4, rpi32-alpine is now an armv7 image" and "Add a rpi64-alpine
  image, for models 3B+, 4B and 5B"). The armv7 Alpine kernel also lacks the
  BCMGENET ethernet driver, so `rpi32-alpine` (now armv7, models 2B, 3B and
  3B+) keeps excluding the Pi 4, and the new `rpi64-alpine` image (aarch64,
  models 3B+, 4B and 5B, booted directly by the firmware) supports it. The
  Pi 1 models were dropped: recent Alpine versions provide a single
  `linux-rpi` kernel per architecture, and the armhf one only supports the
  Pi 1.
- `rpi32-sd-update`: **done** (commit "rpi32-sd-update: only list models
  booting from a SD card"). The policy is to use a SD card on older models
  (<= 3B) and no SD card on newer ones (>= 3B+), so this image now only
  lists models up to 3B (its label was inherited from rpi32-debian). Thus
  the 32-bit U-Boot that walt-node-boot's `config.txt` selects for the Pi 4
  on SD cards does not matter.

## 4. Harmonize the OpenWrt-based images

**Done** (commit "rpi32-chirpstack: share the walt firewall zone with the
openwrt image"): like `pc-x86-64-openwrt` (commit "pc-x86-64 openwrt: keep
netifd away from the walt-net interface"), the chirpstack image now keeps
the firewall enabled and `/etc/init.d/walt-net` adds the walt-net device to
firewall zone `walt`.

Closed (2026-11-24): the initramfs NFS mount retry of `pc-x86-64-openwrt`
(commit "pc-x86-64 openwrt: retry the NFS root mount in the initramfs") does
not apply to chirpstack for now, since on rpi boards the kernel mounts the
NFS root itself, without an initramfs. The user plans to rework the
chirpstack image later (rpi5b support, which will need an initramfs to boot
as a VPN node); the retry can be reconsidered then.

## 5. Image metadata

- Architecture labels: **rejected**. Declaring the real ARM platform in the
  image metadata (tested with `docker build --platform`) works for clone,
  shell, build and boot, but podman then prints "image platform
  (linux/arm64) does not match the expected platform (linux/amd64)" in
  `walt image shell` and `walt image build`. Newer servers could pass
  `--platform` to podman, but older servers would show the warnings, and
  multi-stage user Dockerfiles would be affected. So images keep the amd64
  platform set by `docker build`, and the node model list remains the
  reference. This is documented in `README.md` ("Image architecture",
  commit "README.md: explain why ARM images declare platform linux/amd64").
- Multi-arch documentation: **done** (commit "publish.py: add architecture
  notes to some image descriptions"). The Docker Hub long description of
  rpi32-debian explains its multi-arch setup (armhf userland plus an arm64
  kernel on Pi 4, `raspbian.sources` restricted to armhf), and the alpine
  rpi images list their supported models.

## 6. Build tooling

**Done** (commits "build.py: build missing local parent images first" and
"Pin the k3s and RTKBase versions installed by featured images"): `build.py`
builds a missing local parent image first (and otherwise indicates the date
of the local image it uses), and the k3s and RTKBase versions are pinned in
`env.py`.

**Done** (commits "build.py: pull the external base images before each
build" and "alpine: take kexec-tools from the Alpine release, not
edge/testing"), 2026-11-24:
- pull policy: with BuildKit, docker build uses a FROM image of the local
  image store (matching platform) without checking the registry, and
  resolves it on the registry only if it is missing. So local
  `waltplatform/*` and rpi-boot-builder images were already used as is
  (`--pull=never` is not needed), but external images (e.g.
  `arm32v7/alpine:3.24.4`, pulled on 2026-11-05) could be outdated.
  `build.py` now pulls the external FROM images, with their platform,
  before each build (tested with `make build.alpine.pc-x86-64`).
- external sources: all pinned (OpenWrt, ChirpStack and u-boot's
  `merge_config.sh` tags, k3s, RTKBase, nanopi-r5 release and
  linux-firmware, rpi kernel archive). Only distribution packages are
  not, which is expected.
- Alpine's kexec-tools is now taken from the release (`community`
  repository) instead of `edge/testing`. This code is disabled
  (`HAS_4671dbc=0`).

- `build.py` doesn't know the dependencies between images. For example,
  `rpi32-rtk-base` is `FROM rpi32-debian:latest`. Building a featured image
  silently uses whatever base image is in the local cache. The Makefile or
  `build.py` could declare and build dependencies first, possibly
  including the `rpi-boot-builder` image from item 1.
- Use a consistent pull policy (`--pull=never` for local base images,
  explicit pulls for external ones) so that builds are reproducible.
- Pin the external sources fetched at build time (OpenWrt and ChirpStack tags
  are pinned; check the others).

## 7. Smoke tests

**Done** (commit "Add a smoke test script for testing images on WalT
nodes"): `tests/smoke.sh`. Image-specific checks exist for the k3s images
only; more can be added in `tests/checks/<image>.sh`.

Add a small script, for example `tests/smoke.sh <image> <node>`, that runs:

- `walt image clone --force docker:waltplatform/<image>:latest`
- `walt node boot`
- `walt node wait`
- a few `walt node run` checks, chosen per image: kernel version, the network
  root is mounted read-only, key services are running, `apt update` works
  when NAT is on

This would make it quicker to re-test all images on hardware before a
release.

## 8. Documentation

**Done** (commit "Document k3s node requirements and the openwrt image
build"). Checked on 2026-11-24: the k3s descriptions (`env.py`) match the
configuration of the live k3s-server node and the walt docs, and
`base/pc-x86-64/openwrt/README.md` matches the Dockerfile.

- k3s featured images: document the node configuration they need:
  - `netsetup=NAT`
  - `boot.mode=hybrid-volatile`
  - `disks=8G[template=swap],16G[template=ext4]`, for the `/local` bind mount
- `pc-x86-64-openwrt`: document how to regenerate `build-files/kernel-config`
  (the procedure is currently only in a Dockerfile comment).

## 9. nbfs read-write mode (network-persistent boot mode)

**Handed over** (2026-11-24): these nbfs issues are handled by another agent.

The rename bug found on 2026-11-13 is fixed in nbfs commit "server: fix
rename of entries when compiled with -DNDEBUG" on `etienne-dev`, which is
deployed on the dev server. The cause was the SQL UPDATE of
`db_rename_entry()` placed inside an `assert()`, which is removed with
`-DNDEBUG`. Remaining issues found while debugging it:

- **State left by the buggy server.** Mounts used in rw mode before the fix
  keep stale lookup rows in `/var/lib/nbfsd/nbfsd-v3.db`. On `apu8-426`,
  after the fixed server was deployed, the node's nbfs client died during
  boot and during `apt update` (root fs gone: "Transport endpoint is not
  connected"). Expiring the mount (`update mounts set expiry = 0 where
  mount_id = <id>`, with nbfsd stopped, then letting nbfsd clean it up) fixed
  it. The client-side crash itself was not root-caused, since no console
  was available. A virtual node in network-persistent mode would make this
  easier. The rw mounts of the virtual nodes `vn-server`, `vn-server-trixie`,
  `vn-server-trixie2` and `vn-server-bookworm-old` were also used with
  the buggy server and may need the same reset.
- **nbfsd aborts on a missing lookup row.** `reverse_lookup()` calls
  `abort()` when an inode has no row, and `get_relative_path()` does the
  same when it cannot walk a path back. This kills the daemon for all
  clients. A per-request error such as ESTALE would be more robust.
- **Trash cleanup and inode numbers.** `clear_trash_content()` (called when
  a mount is opened) deletes lookup and request rows by inode number only
  (`entry_ino` is global, not per mount). Lookup inode numbers are sqlite
  rowids without AUTOINCREMENT, so they are reused after rows are deleted,
  for example when a mount expires. A trash entry left over from an expired
  mount could then discard rows that belong to another file or mount.
  Possible fixes: restrict the discards to the mount being opened, or clear
  the trash when the mount's cache expires.

## 10. walt server: one stuck node connection blocks the hub

**Done** (walt-python-packages commit "server: a stuck client connection no
longer blocks the server", tag `future-v11`), tested live on 2026-11-23. The
blocking read was in `TCPServer` (common), so server-main's TCP server (port
12347) had the same issue. A new connection is now handled by a
`ListenerWrapper` registered in the event loop: it reads the request id only
when data arrives (the end of the line must arrive within 2 seconds), closes
the connection if nothing arrives within 30 seconds, then creates the
request listener and passes it the next events. server-hub reads the target
API line with the same 2 seconds timeout. Remaining limit: a client sending
half a line and then freezing still blocks the process for up to 2 seconds;
and later messages (e.g., pickled API calls) are still read with blocking
reads.

Related cleanup, merged into commit "evloop: make the event
loop the sole owner and closer of watched files": since this commit, the
event loop gets the fd from the watched file, not from
`listener.fileno()`, so the unused `fileno()` methods of 21 listener
classes were removed (kept on `ProcessConnector`, `SensorLogsMonitor` and
file-like objects, which still need it).

On 2026-11-13, the `server-hub` process (pid 2307) was blocked in a
blocking `recv()` on a connection from `apu8-426` (192.168.222.47 to port
12345). The node had opened the connection and then lost its root
filesystem. All walt commands failed with "Network connection to WalT
server failed!", and nodes could not report that they had booted, so boot
timeouts caused reboot loops. Killing that TCP connection
(`ss -K dst 192.168.222.47 dport = <port>`) unblocked it. The hub should
use non-blocking reads or a timeout when it reads the first message of a
new connection.

## 11. walt server: check the switch port before turning PoE off

**Done** (walt-python-packages commit "server: check the switch port before
turning PoE off", tag `future-v11`), tested end to end on 2026-11-23: with a
node moved to a switch port where walt still recorded another node, `walt
node reboot --hard <old node>` failed with "detected another device on this
switch port" (shortened after the test), the obsolete topology entry was
forgotten, and the moved node kept running (walt-lldp-monitor was disabled
in its image, since it may already report such changes). When turning PoE
off, `walt-set-poe` receives the node MAC and reads the MACs detected on the
port (LLDP neighbor table and forwarding table, as `walt device rescan`
does). If other MACs but not the node one are detected, it exits with code 2
without touching PoE, and the server forgets the topology entry. If nothing
is detected, or the tables cannot be read, the behavior is unchanged. The
PoE operation itself still uses the port mapping heuristics of `snmp/poe.py`
(they assume LLDP port number == ifIndex). The user filed the issue for a
more reliable mapping (`dot1dBasePortIfIndex`, etc.):
https://github.com/drakkar-lig/walt-python-packages/issues/170. `walt node
reboot` now exits with 1 when the reboot fails (item 14).

This item is for walt-python-packages, not walt-images.

**Problem.** The walt database (`walt device tree`) may still record an old
device on a switch port after that device was unplugged. If a different
node is now plugged into the same port, turning PoE off for the old device
cuts the power of the new one. This happens with:

- `walt node reboot --hard <old-node>`
- powersave, when the old device was a free node and its
  `powersave.timeout` expires

**Seen on 2026-11-13.** `walt device tree` still showed `node-dd68a7`, a
free node unplugged long ago, on `switch-8efa0f` port 5. `nanopi` had been
plugged into that port in the morning. When the powersave timeout of
`node-dd68a7` expired, the server turned PoE off on port 5 and so powered
`nanopi` off. `walt-lldp-monitor` (in the new images) corrects the
topology once the node has booted, but the node may not have finished
booting, or its LLDP daemon may not have seen the switch yet.

**Proposal.** Just before turning a port's PoE off, read the switch
forwarding table (FDB) for that port through SNMP:

- if a MAC address other than the expected node's is learned on the port,
  do not power it off. Mark the topology entry as obsolete
  (`forget_topology_entry_for_mac()`, as `node_bootup_event()` already does
  in `powersave.py`), and log or report an error that suggests running
  `walt device rescan`.
- if the expected MAC is learned, go ahead.
- if no MAC is learned, the device may be idle and its FDB entry may have
  expired (often after about 5 minutes). The server could either keep the
  current behaviour or ping the node first. For powersave, the safest
  choice is to skip the power-off.

**Where in the code** (`server/walt/server/`):

- `processes/main/poe.py`: `PoEManager.wf_nodes_set_poe()` /
  `_wf_sw_port_set_poe()` (runs `walt-set-poe`). A check step here would
  cover both callers when `poe_status` is False.
- callers: `processes/main/nodes/powersave.py` (`_check()`,
  `_wf_toggle_power_on_nodes()`) and `processes/main/nodes/reboot.py`
  (`wf_poe_reboot()`, `wf_poe_poweroff()`).
- `snmp/bridge.py`: `VLANCapableBridge.get_macs_per_port()` already reads
  `dot1qTpFdbPort` / `dot1qTpFdbStatus` (learned entries). Note that FDB
  port numbers are bridge port numbers (`dot1dBasePort`). They may need
  mapping (`dot1dBasePortIfIndex`) to the port numbering used for
  LLDP/PoE (see the port correlation logic in `snmp/poe.py`).

## 12. walt server: crash when a vnode reboots before it is registered

**Done** (walt-python-packages, tag `future-v11`), tested live on 2026-11-23:
- commit "server: exit with a failure status when a subprocess fails": the
  daemon exits with a failure status when a subprocess fails (it still exits
  with 0 on SIGTERM), and the unit has `RestartSec=5`.
- commit "server: serve walt clients only when startup is complete":
  server-hub holds the requests of walt clients (CSAPI) until server-main
  calls `release_csapi()` at the end of its startup workflow, which includes
  the startup of virtual nodes ("Ready." is printed at this time). The other
  APIs are forwarded immediately, since the startup uses them
  (`walt-exports-update` calls `SSAPI.get_exports_info()`). So a client
  request can no longer reach a vnode that is not registered yet; the
  `vnode_*` methods were left as is.

On 2026-11-13 at 12:30, `walt-server` crashed with
`KeyError: '52:54:00:ed:6a:16'` in `nodes/manager.py`,
`vnode_hard_reboot()` (`self.vnodes[node_mac]`). The server had just been
restarted, and `walt image clone --force` rebooted `vn-openwrt` before
`restore()` had registered its virtual node. `vnode_hard_reboot()` (and
probably the other `vnode_*` methods) should handle a missing entry, for
example by starting the vnode or reporting an error to the caller.

Also, systemd did not restart `walt-server` after this crash: the unit has
`Restart=on-failure`, but the daemon exited with status 0 ("Deactivated
successfully") despite the unhandled exception. The daemon should exit with
a non-zero status when a subprocess crashes. (At 12:20, during a disk-full
period, systemd did restart it, but the start rate limit stopped it after
6 failed attempts within 8 seconds; a `RestartSec=` of a few seconds would
let it retry for longer.)

## 13. Housekeeping

- **Done**. Remove the Raspberry Pi 400 from the supported boards. It was
  added around 2020, at the request of a potential user, as an alternative
  while Pi 4 boards were hard to find. It was never tested on real hardware
  and was probably never used. This means removing `rpi-400` from the image
  labels, the `overlays/*/boot/rpi-400` directories, the `rpi-400` dtb
  entries in the FIT images, and `LABELS_PER_BOARD_MODEL` in `env.py`. The
  walt documentation in walt-python-packages also mentioned the Pi 400 and
  the Coral board: **done** (commit "doc: remove the Raspberry Pi 400 and
  the Coral dev board", tag `future-v11`).
- **Done**. Remove the obsolete Mendel (coral-dev-board) image.
- `rpi32-rtk-base`: report upstream that rtkbase's
  `install_polkit_rules.sh` misdetects polkit through `dpkg-query -W`.
  The image works around this by installing `polkitd` explicitly.
  Filed by the user: https://github.com/Stefal/rtkbase/issues/566.
- **Done** (commits "alpine: upgrade to 3.24.4, rpi32-alpine is now an armv7
  image" and "Add a rpi64-alpine image, for models 3B+, 4B and 5B"). Upgrade
  Alpine (deferred during the trixie migration): 3.18.4 -> 3.24.4. mkinitfs
  now builds a usr-merged initramfs and silently produced an incomplete one
  (no root mount) because of our `/sbin/mount.nbfs` symlink; fixed, and
  mkinitfs failures now abort the build.
- The rpi-2-b node did not reboot automatically after a kernel panic
  ("Mounting root: failed", then "SMP: failed to stop secondary CPUs"). A
  `panic=<seconds>` kernel parameter might help, to be checked.
  Checked on 2026-11-24: the rpi32 images already pass `panic=15` (u-boot
  script `compute-bootargs.sh`; rpi64 images in `cmdline-*.txt`). A panic
  triggered at runtime (`echo c > /proc/sysrq-trigger`) on rpi2b rebooted
  the node within ~30 s, both with rpi32-debian and rpi32-alpine kernels.
  The original hang ("Mounting root: failed" comes from Alpine's
  initramfs, during the Alpine upgrade) happened when "SMP: failed to stop
  secondary CPUs": the restart itself hung, probably intermittent.
  The hardware watchdog is already armed before the kernel starts
  (walt-node-boot, since 2023-01: `dtparam=watchdog=on` in config.txt, and
  u-boot `CONFIG_WATCHDOG_AUTOSTART`, 15 s, `WDT_BCM2835`), but the SD
  card of rpi2b has older boot files (`walt.date`: 2022-02-14), kept on
  purpose to test new images with old boot files. Possible explanation of
  the hang anyway: the rpi32 kernel has `WATCHDOG_HANDLE_BOOT_ENABLED=y`
  and `WATCHDOG_OPEN_TIMEOUT=0`, so it pets a watchdog left running by
  u-boot until userspace opens it, without limit. In the initramfs (or in
  images where nothing opens the watchdog, e.g. Alpine: only Debian sets
  systemd's `RuntimeWatchdogSec=180`), a CPU that was not stopped after
  the panic may keep petting it. Possible fixes (not done, to discuss):
  kernel parameter `watchdog.open_timeout=<s>` (the kernel stops petting
  if userspace did not open the watchdog in time; the command line is
  defined per image, so it can be added only to images whose userspace
  opens the watchdog), and a watchdog daemon in Alpine
  images (e.g. busybox `watchdog`). Filed by the user:
  https://github.com/drakkar-lig/walt-python-packages/issues/171.

## 14. walt client: exit codes and failures

**Done** for the exit codes (walt-python-packages commit "client: fix exit
code 0 returned on failures (plumbum 2)", tag `future-v11`, implemented as
planned below): failing commands now exit with code 1. The workarounds in
`tests/smoke.sh` remain useful with older walt clients.

walt commands may return exit code 0 when something failed, which breaks
scripts (e.g., `tests/smoke.sh`, which now works around both cases below).
All commands should return a non-zero exit code on failure.

- **Root cause found** (2026-11-13): by convention, the `main()` method of a
  walt client command returns `False` on failure, and
  `client/walt/client/wrap.py` converts `SystemExit(False)` into exit code 1.
  But plumbum 2.x (the server pins `plumbum==2.0.2`, and the client accepts
  `plumbum>=1.7.2`) ends `Application._parse_and_dispatch()` with
  `return inst, retcode or 0`, so `False` becomes `0` before the wrapper
  sees it. Thus all walt commands returning `False` exit with code 0. For
  instance, `walt image clone docker:waltplatform/does-not-exist:latest x`
  prints "No such remote image" and exits 0. This was not noticed because
  plumbum was upgraded to 2.x recently.

  **Planned fix** (walt-python-packages, `client/walt/client/application.py`):
  convert the return value of `main()` in walt's own base class, before
  plumbum sees it, which works with both plumbum 1.x and 2.x:
  ```python
  class WalTApplication(cli.Application):
      def __init_subclass__(cls, **kwargs):
          super().__init_subclass__(**kwargs)
          main = cls.__dict__.get("main")
          if main is not None:
              @functools.wraps(main)
              def wrapped_main(self, *args, **kwargs):
                  res = main(self, *args, **kwargs)
                  if res is False:
                      return 1
                  if res is True:
                      return 0
                  return res
              # plumbum reads the positional arguments with
              # inspect.getfullargspec(), which ignores __wrapped__
              wrapped_main.__signature__ = inspect.signature(main)
              cls.main = wrapped_main
  ```
  Setting `__signature__` is required: without it, plumbum sees
  `(*args, **kwargs)`, so argument validators (such as `IMAGE_CLONE_URL`)
  are skipped and the help is wrong. This sketch was tested with plumbum
  2.0.2 (exit codes, validators, too many arguments, help). The `False`/`True` handling of
  `wrap.py` can then be removed. Check the commands whose `main()` is not
  defined in a `WalTApplication` subclass, and add a test such as:
  `walt image clone docker:waltplatform/does-not-exist:latest x; [ $? -eq 1 ]`.
- ~~`walt node wait --timeout <t>` did not return in some cases (node not
  booting).~~ **Not a bug** (analysed on 2026-11-23 from the server journal
  of 2026-11-13): `walt node wait --timeout 600` did time out after exactly
  600 s, but returned 0 because of the plumbum 2 issue above.
  `tests/smoke.sh` then ran its checks with `walt node run`, which waits for
  the node bootup without any timeout, and that command hung. Fixed by the
  exit code fix; `tests/smoke.sh` now also checks the output of `walt node
  wait` for "Timeout was reached" (walt-images commit "tests/smoke.sh:
  detect a walt node wait timeout from its output", for older clients).

- **Done** (commit "client: return the exit status of remote commands and
  shells, and reboots", tag `future-v11`), tested live on 2026-11-24: `walt
  node run` and `walt node shell` exit with the status of the remote command
  (highest one with several nodes). The client sends a random marker in the
  request parameters; the server then runs the command through `sh -c '"$@";
  printf "\000%s%d\n" "$WALT_EXIT_STATUS_MARKER" $?'`, and the client
  removes this last line from the output. It holds back only a final NUL
  byte possibly followed by the beginning of the marker, released after 50
  ms without more data (first version held back any `_`, which delayed the
  echo of typed underscores in `walt node shell`). No compatibility code:
  clients auto-upgrade to the server version. A missing status line
  (connection ended abnormally) gives 255, like ssh. Tested with and without
  a terminal, several nodes, binary output, stdin, `walt node shell` (`exit
  7`), old-style requests, new client with the old server. `walt node
  reboot` (and `boot`, `acquire`, `release`) exit with 1 when the reboot
  fails. Same exit status handling for `walt advanced sql`, `walt device
  shell`, `walt device ping` and `walt node ping` (server now runs `ping -c
  10 -W 1`, so ctrl-C after some replies gives 0); not for `walt image
  shell` (the user may want to save the image even if the last command
  failed). Note: a remote shell killed by a signal gives 255 (ssh's
  convention).
- **Done** on 2026-11-25 (branch `v11-fixes`, tag `future-v11` moved to
  "client, server: exit with 1 when more commands fail", `etienne-dev`
  rebased on it; not pushed yet):
  - "api: fix acquire() and release() on sets of nodes, update the doc":
    python API, `node_set.acquire()` and `node_set.release()` were broken;
    doc method lists updated.
  - "dev/test.sh: do not use or remove $TMPDIR": `dev/test.sh` no longer
    uses or removes `$TMPDIR`.
  - "node/device config: exit with 1 when the configuration fails": `walt
    node config` / `walt device config` exit 1 on failure.
  - "api: raise OperationFailedException when an operation fails": python
    API raises `walt.client.exceptions.OperationFailedException` when an
    operation fails (boot, reboot, wait, config get/set, create_vnode,
    get_nodes, remove, rename, image build/clone, get_logs), instead of
    printing an error and returning normally; new "Error handling" section
    in `scripting.md`; tests in `test/py-api-*.py`.
  - "server: subprocesses must not inherit NOTIFY_SOCKET": server
    subprocesses no longer inherit NOTIFY_SOCKET (see section 17).
  - 'client: answer "no" to yes/no questions when stdin is closed': yes/no
    questions answer "no" when stdin is closed.
  - "client, server: exit with 1 when more commands fail": more commands
    exit 1 on failure: `walt node create / remove / rename / cp ...
    booted-image`, `walt device rename / forget / rescan / port-config`,
    `walt log add-checkpoint / remove-checkpoint`, `walt advanced
    fix-image-owner`; tests added in `test/walt-*.sh`. Tests:
    py-api-nodes/images/logs (46/46), walt-node.sh (20/20) and walt-log.sh
    pass; the new cases of walt-device.sh and walt-advanced.sh were checked
    by hand (these suites rename a device, rescan the network and update
    default images).

## 15. walt server: clone failure analysis

On 2026-11-13, `walt image clone --force docker:waltplatform/rpi32-alpine:latest
smoke-rpi32-alpine` failed with `podman.errors.exceptions.ImageNotFound`,
and the failure deleted the user's existing image (its backup remained as
`localhost/walt/clone-temp:a68d5ec5`).

The trigger was an image removed with `podman rmi`, outside of walt, while
the server's image store still listed it. **Not to be fixed**: the podman
repository is internal to walt (owned by root on production servers), so
this state is not possible there; users who build images themselves use
docker or `walt image build`.

Clone failures in a consistent state were reviewed (pull errors, which
raise an exception through `RegistryClientBase.checker()`; verification
steps returning `False`, which always run before any image is modified;
errors when tagging the cloned image): `WorkflowCleaner.cleanup()`
restores the backups correctly in these cases. No specific fix needed.
The only problem left is the exit code (see item 14).

## 16. walt image shell: failed systemd units on emulated images

**Done** (commits 'debian: fix systemd failures in "walt image shell" on
emulated images' and 'tests/image-shell-debian.sh: test "walt image shell"
with postgresql'), tested on 2026-11-23. In `walt image shell`, debian
images start systemd in the container. On emulated images (rpi32-debian on
the amd64 server), the units declaring credentials (`LoadCredential=`,
`ImportCredential=`...) failed with `243/CREDENTIALS`: systemd forks
`(sd-mkdcreds)` in a new mount namespace, and qemu-user rejects this
`clone()` with EINVAL. The state was "degraded", with systemd-journald,
systemd-tmpfiles-setup, systemd-sysusers, etc. failed. Native images
(pc-trixie) were fine. `walt-image-shell-start` now resets the credentials
of these units with drop-ins in `/run/systemd/system` (not saved in the
image). postgresql worked even before the fix. New test:
`tests/image-shell-debian.sh <image>` (postgresql in a derived image, built
with `walt image build`; no node needed): 1 failure on the current
rpi32-debian build, 2 passes with the fix.

To do:
- rebuild and publish the debian images to ship the fix: **rebuilt** on
  2026-11-24 (rpi32/rpi64/pc-x86-64/nanopi-r5c debian, and the featured
  k3s-server, k3s-agent, rpi32-rtk-base, rpi32-sd-update,
  rpi32-serial-monitor); `tests/image-shell-debian.sh` passes on the 4
  debian base images, and `tests/smoke.sh -r rpi32-debian rpi3bp` passes
  (6/6). Publishing is left to the user.
- **Done** (commit "debian: run the walt-image-shell-{start,shutdown}.d
  scripts"): `walt-image-shell-start` and `walt-image-shell-shutdown` never
  ran the scripts of `/bin/walt-image-shell-{start,shutdown}.d/` (`ls dir/*`
  already prints full paths, and the loop prefixed the directory again).

## 17. walt server: node-rw mounts left after an abrupt stop

Found on 2026-11-25. After walt-server was stopped abruptly (see the
NOTIFY_SOCKET bug below), the buildah node-rw containers of the
network-persistent nodes stayed mounted (under
`/var/lib/containers/storage/overlay/*/merged`). `walt-server-cleanup`
(ExecStartPre) only unmounts mounts under `/var/lib/walt` and keeps
node-rw containers (as it should, they hold the node changes), but does
not unmount them. At the next start, `buildah mount --storage-opt
mountopt=nfs_export=on` failed with "device or resource busy", and these
nodes could not boot. Running `buildah umount` on these containers
(server stopped) fixed it.

Also, a process started in a private mount namespace while these
overlays are mounted (e.g., a test using `unshare -m`) keeps copies of
them, and the overlay directories stay "in use": the server cannot mount
them again until this process ends. Such tests should use
`unshare --propagation slave`.

Related fix (walt-python-packages, `v11-fixes`, e930c4a6): podman run
from server-blocking inherited NOTIFY_SOCKET and sent
`MAINPID=<conmon>`; when the container exited, systemd stopped
walt-server (this happened with `walt node cp <node>:<path>
booted-image`).

To do:
- `walt-server-cleanup`: `buildah umount` the node-rw containers (without
  removing them).

## 18. debian images: ptpd on the WalT network interface

**Done** (walt-images commit "debian: native ptpd unit, running on the WalT
network interface", pushed on `etienne-dev`): `/etc/ptpd.conf` hardcoded
`eth0`, which does not exist with predictable interface names (pc-x86-64:
`ens3`), nor is the WalT network on nanopi-r5c (`eth1`). The images now ship
a native `ptpd.service` (replacing the unit generated from the SysV script)
running `/usr/bin/walt-ptpd`, which starts `ptpd --foreground -i <iface>` on
the interface used to reach the WalT server, and fails if it cannot be
found. Not started in "walt image shell" containers, nor on RPi5 VPN nodes
(`walt-vpn` interface). `TimeoutStopSec=5` (the generated unit could delay
shutdown up to 35 s). Tested on a virtual node (ens3, PTP_LISTENING, failure
cases).

Rebuilt on 2026-11-25: rpi32/rpi64/pc-x86-64/nanopi-r5c debian, and the
featured k3s-server, k3s-agent, rpi32-rtk-base, rpi32-sd-update,
rpi32-serial-monitor. `tests/image-shell-debian.sh` passes on the 4 base
images, `tests/smoke.sh -r rpi32-debian rpi3bp` passes (6/6).
Publishing is left to the user.

Checked with `tests/smoke.sh` (new ptpd check in `tests/checks/common.sh`):
rpi5b (`-i eth0`), nanopi-r5c (`-i eth1`), rpi5b-vpn (not started, VPN
node, after the fix of item 20).

## 19. pc-x86-64-freebsd image (prototype)

**Imported** on 2026-11-25 from the prototype repository (`~/testbuild`)
into `base/pc-x86-64/freebsd` (walt-images commit "freebsd: new
pc-x86-64-freebsd image (prototype)", with a README.md on its design). Fixes
found while testing it:
- qemu bsd-user: rlimit resource numbers were not converted to Linux ones;
  pkg 2.9.2 (`setrlimit(RLIMIT_NPROC, 0)`) then failed with "Unable to drop
  privileges: no 'nobody' user", so the image did not build anymore
  (new patch `qemu-bsd-rlimit.patch`).
- `walt node save` (walt-python-packages `v11-fixes`, commit
  "walt-dump-diff-tar: fix symlinks, unnamed owners and hidden whiteouts"):
  `walt-dump-diff-tar` hard linked symlinks (FreeBSD's `link()` follows
  them: "Cross-device link" on `/etc/motd`), failed on directories owned by
  unnamed users (`chown UNKNOWN`), and linked all hidden whiteouts at a
  wrong path (`$f` instead of `$wh`), so removals were lost. Tested on a
  virtual node (network-volatile): boot in 32 s, sshd, `walt node save` with
  an added and a removed file, `walt image build` with `FROM` and `pkg
  install`, `walt image cp`.

To do:
- other boot modes (network-persistent, hybrid-*), physical nodes;
- update to a supported FreeBSD release (14.3 is end of life);
- the image is 2.07 GB, git pulls python312 (220 MB): consider git-lite;
- `pkg clean -a` does nothing under the emulation ("Nothing to do").

## 20. rpi64-debian: RPi5 VPN node does not boot

**Fixed** on 2026-11-25 (walt-images commit "rpi64-debian: fix VPN boot
(setgid ssh-agent)", pushed). Found with node rpi5b-vpn: with rpi64-debian
(builds of 2026-11-10 and 2026-11-25), the node rebooted in a loop (HTTP
boot every ~55 s, never connecting to the VPN). The serial console showed
`cp: can't stat 'export'`, then `Empty read.` (tap-wrap), then a kernel
panic ("Attempted to kill init"). Cause: `mini_ldd` in the initramfs VPN
client ran each binary with `LD_TRACE_LOADED_OBJECTS=1` to list its
libraries; on trixie, `ssh-agent` is setgid `_ssh`, glibc ignores this
variable for setgid binaries, so `ssh-agent` really ran and its output was
parsed as libraries. Now `ld-linux-aarch64.so.1 --list` is used. With the
fix, the node boots over the VPN in 37 s, and `tests/smoke.sh rpi64-debian
rpi5b-vpn` passes (7/7, including "ptpd not started (VPN node)").

Also: walt-server-vpn logs a traceback at each client connection
(`OSError: [Errno 9] Bad file descriptor` in `services/vpn.py`, line 82),
even when the boot succeeds.

To do:
- rpi64-debian must be republished with this fix (rebuilt locally on
  2026-11-25 at about 17:20).
- check the walt-server-vpn traceback.

## 21. RPi5 VPN nodes: boot.img cache on a SD card, VPN evolutions

**Design, discussed on 2026-12-08** (not implemented). RPi5 VPN nodes will
be deployed in distant places, behind 5G gateways (wired ethernet):
downloading `boot.img` (22-31 MB) at each boot should be avoided. Later
steps: VPN boot over wifi (walt-python-packages issue #172, which also
relies on a SD card copy of `boot.img`), and over a mobile network (e.g.
5G hat).

### Firmware facts (tested on rpi5b-vpn, bootloader 2025-12-08)

- With `SIGNED_BOOT=1` in the EEPROM config and only the customer key of
  the EEPROM (`rpi-eeprom-config -p`, no OTP key: "Customer key hash
  000...0"), the firmware boots a SD card holding only `boot.img` and
  `boot.sig` (no `config.txt` or `boot_ramdisk=1` needed) and verifies
  the signature. In the device tree, `chosen/bootloader/boot-mode` is 1
  (SD; 7 for HTTP) and a property `signed` (1) appears.
- With a corrupted `boot.img`: "Bad signature boot.img", "Error 12
  loading boot.img", then the next mode of `BOOT_ORDER` (HTTP boot) is
  used. Verifying a 22 MB `boot.img` takes about 2 s.
- `chosen/bootloader/boot_img_sha256` is not exposed (rpi-eeprom release
  notes: "if signed boot is enabled", probably meaning OTP secure boot).
  It will not be used.
- HTTP boot is always signed, whatever `SIGNED_BOOT`.
- EEPROM backup and console log of the tests:
  `ibiza:/root/rpi5b-vpn-eeprom-test/` (the EEPROM was restored).

### SD card cache

- A dedicated SD card (never the recovery SD card, which is reused for
  several nodes): FAT32, prepared from a new walt-node-boot archive which
  holds a marker file (e.g. `WALT-VPN-BOOT-CACHE.txt`, explaining what the
  card is for). The node only writes to a card holding this marker.
- EEPROM: `SIGNED_BOOT=1`, `BOOT_ORDER=0xf71` (SD, then HTTP).
- One rule in the initramfs, once the node is in the walt network
  (shell-based only, no other path):
  - booted image: if `boot-mode` is 1 (SD), the one whose sha256 is the
    first line of the card's `boot.sig`; if 7 (HTTP), the server's
    current one;
  - if it is not the server's current one (first line of the server's
    `boot.sig`, `/walt-vpn/per-ip/<ip>/boot.sig`): remove `boot.img` and
    `boot.sig` from the card and reboot (the firmware then HTTP-boots
    the right image);
  - after an HTTP boot, if the card has the marker but no valid cache:
    download `boot.img` and `boot.sig`, check that the sha256 of
    `boot.img` is the first line of `boot.sig`, write them (temporary
    names, then rename), and continue booting (no reboot);
  - on any failure (no card, card full, download error): log it and
    boot as today.
- So only images supporting the cache write to the card, and they only
  write their own `boot.img`: older images (e.g. the published
  rpi64-debian) never do, and booting one of them from a cache-capable
  image empties the card. No "sd-cache" image feature is needed.
- Cost: a change of image (`walt node boot`) downloads `boot.img` twice
  (HTTP boot, then cache); other boots only download `boot.sig` (602
  bytes).
- The shared function goes into `walt-vpn-tools`, called by the 3
  initramfs (debian `scripts/walt`, openwrt `init` also used by
  chirpstack, alpine mkinitfs). Each needs the SD card (mmc) and vfat
  drivers.

### Single VPN boot mode

The permissive mode is removed: it cannot use the SD cache
(`SIGNED_BOOT=1` also applies to TFTP, so it would lose its unsigned
fallbacks), and the enforced mode with the SD cache covers its main
benefit (booting when the HTTP entrypoint is down). A board moved to
another platform uses the recovery SD card. In walt-python-packages:
remove the setting from `walt-server-setup`, keep `node-conf/boot-mode`
answering `enforced` for older images, update `vpn.md`,
`vpn-security.md`, `vpn-boot.md`. Already enrolled nodes reflash their
EEPROM at the next boot (`walt-vpn-auto-enroll` compares the mode, and
must also compare `SIGNED_BOOT` and `BOOT_ORDER`).

### walt-vpn-auto-enroll maintained by the server

- Move it to the server's `NODE_SCRIPTS` (`mount/setup.py`), installed in
  `/bin`. On debian (merged `/usr`) it overwrites
  `/usr/bin/walt-vpn-auto-enroll`, and the systemd unit of the published
  rpi64-debian runs `ExecStart=walt-vpn-auto-enroll` (path lookup), so
  this image runs the server's version without being rebuilt. Other
  images (not published) point their service to
  `/bin/walt-vpn-auto-enroll`, with a guard for older servers
  (e.g. `ConditionPathExists`).
- It stays in sync with the httpd endpoints (`/walt-vpn/node-conf/*`,
  `/walt-vpn/enroll`), and changes (e.g. the removal of the permissive
  mode) need no image republication.
- Contract with images, to be written in the script header: only use the
  tools of the published rpi64-debian (`curl`, `ssh-keygen`,
  `ssh-keyscan`, `rpi-eeprom-config` with pycryptodomex,
  `rpi-eeprom-update`, `flashrom`, the server's `walt-log-*`).
  Accepting a plain POST body for the enrollment (besides multipart)
  would allow busybox `wget --post-file` instead of curl.
- Possible later step: the server builds the EEPROM image (no python in
  images); but the node's private key is part of the EEPROM config.
- The initramfs part (`walt-vpn-client`, `walt-vpn-tools`, cache rule)
  stays in images (inside the signed `boot.img`). So the server keeps
  answering the requests of older initramfs (`node-conf/*`, ssh
  `check-in-walt-net`, `per-ip` boot files).

### Image VPN features (for wifi, 5G...)

- Dockerfile `LABEL walt.vpn.features="wifi-boot,5g-boot"`
  (comma-separated like `walt.node.models`; missing label = no feature;
  plain ethernet VPN boot is the baseline, never listed). Labels are
  readable without mounting the image (like the checks of
  `walt.node.models` in `imagecheck.py`, `clone.py`, `search.py`), and
  inherited by images built `FROM` it. `/etc/walt/image.spec` serves
  another purpose (server/image features matched at setup, needs a
  mount).
- Features required by the node (how it reaches the network: wifi, 5G):
  the server records them (e.g. at enrollment) and checks them at
  `walt node boot` (clear error if the image lacks them).
- If a node needs to read features of the target image in its
  initramfs: at mount, `setup()` writes `boot/rpi-5-b/walt-vpn-features`
  from the label (one feature per line, empty if no label), served by
  the existing `per-ip` route. The mount code needs the image labels
  (`podman image inspect`, or given by the caller).
- Risk: a label becomes wrong if a user replaces the kernel/initramfs in
  `walt image shell` (to be documented).

### Plan

1. **SD cache, simple rule**: **done** on 2026-12-08 (not pushed):
   - walt-python-packages `etienne-dev` "vpn: single boot mode,
     enrollment script provided by the server" (inclusion in v11, to be
     released on 2026-12-16, to be decided);
   - walt-images `etienne-dev` "rpi5 VPN: SD card cache of the boot
     files" and "rpi5 VPN: enrollment script overridden by the server";
   - walt-node-boot `master` "rpi: archive rpi-5-vpn-sd-cache.tar.gz"
     (to be published on the website).

   Tested on rpi5b-vpn (entrypoints of ibiza set to ibiza.imag.fr,
   server installed with `make install`): with rpi64-openwrt, HTTP boot
   then copy to the card, then boots from the card (no HTTP download),
   `walt node boot` to rpi64-chirpstack (older initramfs): card emptied,
   HTTP boot; the published rpi64-debian (Docker Hub, 2026-04-21) runs
   the server's script (its service finds `/usr/bin` = `/bin`), which
   reflashed the EEPROM (`0xf71`, `SIGNED_BOOT=1`), then boots over HTTP
   ("Already up-to-date"). Not rebuilt/tested: rpi64-debian, rpi64-alpine,
   rpi64-chirpstack. No `walt.server.minversion` label: rpi64-debian is
   the default image of the rpi-5-b model, also for older servers. So
   images keep their own (older) `walt-vpn-auto-enroll`, at
   `/bin/walt-vpn-auto-enroll` (moved there at build time when `/bin` is
   not `/usr/bin`), and recent servers override it (tested with
   rpi64-openwrt on 2026-12-09). Per-server-version default images were
   considered (labels), but that would be a bigger design change.

   Observed: `walt node boot rpi5b-vpn rpi64-debian` while the node ran
   rpi64-chirpstack did not reboot it; it had to be power-cycled.
   Investigated on 2026-12-09: not related to the OS family (soft reboots
   openwrt -> debian and debian -> openwrt work). `make install` had just
   restarted walt-server, so the node was rebooting (lost net-service
   connection) when `walt node boot` came: soft reboot impossible, PoE
   reboot impossible (VPN node), and the CLI reported it (hidden by my
   `| tail -1`). The node then finished booting the old image. Fixed in
   v11 ("server: forget the net-service listener of disconnected nodes"):
   the error now says "node is not booted yet" instead of "communication
   issue, reboot the node". The remaining race (image change while a
   node without PoE boots, which could leave it on the old image) is
   fixed in v11 too ("server: reboot booting nodes when their bootup
   completes"): the server sends REBOOT when the node's net-service
   connects (within its boot timeout); tested on rpi5b-vpn.
2. **Image VPN features**: **done** on 2026-12-09 (not pushed), in v11:
   walt-python-packages `v11-fixes` "vpn: image VPN features (label
   walt.vpn.features)" (setup() writes `boot/rpi-5-b/walt-vpn-features`
   from the label, read with `podman image inspect`; empty file if no
   label; documented in vpn-boot.md, section 6), and walt-images
   `etienne-dev` "rpi5 VPN: label walt.vpn.features=sd-cache" (at the end
   of the 4 rpi64 Dockerfiles, to keep the build cache). Tested on
   rpi5b-vpn: the per-ip route serves `sd-cache` for the rebuilt
   rpi64-openwrt, an empty file for rpi64-debian. Mount images are
   discarded when the server stops, so after an upgrade all images get
   the file. Not done yet: the server-side check at `walt node boot`
   (features required by the node, e.g. `wifi-boot`): nothing to check
   until a node can require a feature, so it belongs to the wifi step.
   Issue #172 proposes a label `walt.vpn.wifi=1`: use a feature of
   `walt.vpn.features` instead.
3. **Early download**: **done** on 2026-12-09 (not pushed): walt-images
   `etienne-dev` "rpi5 VPN: feature sd-cache, early download of the boot
   files" (also: both paths only cache images with feature `sd-cache`,
   checking that `boot.sig` did not change meanwhile; a missing features
   file, i.e. server < v11, means no feature), doc in walt-python-packages
   `v11-fixes` "vpn: image VPN features". Tested on rpi5b-vpn (console on
   honshu): card from the old initramfs emptied, HTTP boot + copy; switch
   to a variant of rpi64-openwrt (other boot.img): early download, then
   boot from the card; switch to rpi64-debian (no feature): card emptied,
   HTTP boot; back to rpi64-openwrt: HTTP boot + copy. Then (user
   request): when booted from the card, a download failure (boot.sig,
   walt-vpn-features, boot.img, or boot.sig changed meanwhile) keeps the
   card and reboots to retry (the card may be the only way to boot, e.g.
   over wifi); only an image without the feature empties the card (a
   node moved to another platform must go through the recovery
   procedure anyway: its EEPROM holds the key of its server). Tested:
   boot.img hidden on the
   server, node looped keeping its card, recovered once restored.
   Original plan:
   when the card's `boot.img` is stale,
   the initramfs reads the features of the target image; if it has
   `sd-cache`, it downloads the new `boot.img` + `boot.sig` to the card
   (checking the sha256) and reboots from the card: one download per
   change of image instead of two. Otherwise (older image) it keeps the
   simple rule (erase, reboot, HTTP boot). This step is required for
   the wifi boot of issue #172: the firmware cannot HTTP-boot over wifi,
   so erasing the card would leave the node unable to boot. In that
   case, if the target image cannot boot over wifi, the node keeps its
   card and waits (as described in the issue).
4. **VPN boot over Wi-Fi** (issue #172), design decided on 2026-12-09,
   on `etienne-dev` (after v11):
   - Node setting `vpn.link`: `ethernet` (default) or `wifi` (later
     `5g`), plus `wifi.ssid` and `wifi.psk` (WPA-PSK only: WPA-Enterprise
     certificates would not fit in the EEPROM config, max 4076 bytes).
     The node reads them at a `node-conf` endpoint (requester IP only).
   - Enrollment script: writes the link and the Wi-Fi credentials in the
     EEPROM (reflashes when they change); `vpn.link=wifi` requires them.
   - Initramfs: uses the configured link only (no fallback to ethernet
     with `wifi`); `wpa_supplicant` and the DHCP client keep running
     after the switch to the rootfs (in `/run`, like `ssh`); the OS must
     not take over `wlan0`.
   - The node's link gives the VPN features it requires: `wifi` requires
     `wifi-boot`. `walt node boot` refuses an image without it (clear
     error). Over Wi-Fi, a target image without `sd-cache` and
     `wifi-boot` never empties the card: the node keeps it and retries.
   - Images: `rpi64-openwrt` first (driver, CYW43455 firmware and
     `wpa_supplicant` already there), then `rpi64-debian`, alpine,
     chirpstack.
   - Tests on rpi5b-vpn: simulate "no ethernet" by disabling the data
     link of switch port 8 while keeping PoE (to be checked), with a
     Wi-Fi network provided by the user.
   - Status (2026-12-09): server part done (walt-python-packages commit
     "vpn: VPN link of nodes, Wi-Fi settings (VPN boot over Wi-Fi)":
     settings, `node-conf/vpn-link` and `node-conf/wifi` endpoints,
     enrollment script, checks, docs) and tested live, except the
     EEPROM reflash with Wi-Fi settings. `rpi64-openwrt` initramfs done
     (walt-images commit "rpi5 VPN: VPN boot over Wi-Fi (rpi64-openwrt,
     feature wifi-boot)"): ethernet boot re-tested OK; Wi-Fi start
     tested on the running node up to the association (no access point
     yet). To test with a real access point: association, DHCP, VPN,
     lease renewal, and that OpenWrt's netifd/wpad does not disturb
     `wlan0` (it sets an empty config on phy0 at boot).
   - Live test on 2026-12-10 (access point on honshu, `walt-vpn-test`):
     OK. HTTP boot then copy to the card over Wi-Fi, then boot from the
     card over Wi-Fi; tunnel over `wlan0`; netifd/wpad leaves `wlan0`
     alone; lease renewals keep the tunnel (2-minute leases). Bug found
     and fixed: brcmfmac waited 60s for the firmware sysfs fallback in
     the initramfs (node looped until the SD card was removed).
   - Pre-existing issue: over ethernet, a VPN node behind a foreign
     network never renewed its DHCP lease (one-shot `udhcpc -q`). Fixed
     for rpi64-openwrt on 2026-12-10 (commit "rpi5 VPN: renew the DHCP
     lease of the physical link over ethernet too"): one persistent DHCP
     client in the shared RAM rootfs for both links
     (`walt_vpn_dhcp_start`, `udhcpc -r` on ethernet); renewals tested
     live on both links. Debian/Alpine use `ipconfig`/their own tools:
     same issue, to fix with their Wi-Fi support.
   - rpi64-debian and rpi64-alpine (2026-12-10, walt-images commit "rpi5
     VPN: common initramfs network setup, Wi-Fi on debian and alpine"):
     the VPN network setup of the three initramfs is now common
     (`walt-vpn-tools`), each image provides a small `walt-vpn-os`.
     Both images get Wi-Fi (label `wifi-boot`) and the lease renewal.
     Alpine gotcha: mkinitfs drops firmware files the modules do not
     declare, so the Pi 5 files go to `/usr/share/walt-vpn/firmware`
     (kernel parameter `firmware_class.path`). Tested live: ethernet VPN
     boot of openwrt, debian, alpine on rpi5b-vpn (persistent udhcpc,
     tunnel), normal boot of debian and alpine on rpi4b-other. Not yet
     tested: Wi-Fi boot of debian and alpine (needs an EEPROM reflash
     with `vpn.link=wifi` and the honshu access point).
   - Wi-Fi boot of debian and alpine tested live on 2026-12-10 (HTTP
     boot, copy to the card over Wi-Fi, boot from the card, change of
     image through the card): OK after three fixes (to squash into the
     debian/alpine commit): debian's initramfs exports
     `MODPROBE_OPTIONS=-qb`, so `modprobe brcmfmac` silently applied our
     blacklist (now unset for this call); `walt_vpn_copy_binary`
     rewrote `libc.so.6` of the RAM rootfs in place while
     `wpa_supplicant` mapped it (SIGBUS, Wi-Fi lost 1s after DHCP: files
     already there are no longer copied); alpine waited ~40s in
     `nlplug-findfs` because cfg80211, without `regulatory.db`, emits
     crda uevents for ~30s (package `wireless-regdb` added, also on
     debian; this also affected ethernet boots). The client now prints
     ssh's errors when the tunnel ends too quickly. Two loops needed
     the SD card to be removed by hand (a broken initramfs on the card).
   - Decided on 2026-12-10, to do next: rename `wifi.ssid`/`wifi.psk`
     to `vpn.wifi.ssid`/`vpn.wifi.psk`; opt-in node setting
     `vpn.wifi.fallback=ethernet` (default `none`): when booting from
     the card over Wi-Fi, rename the boot files before the network
     setup and restore them on success, so that any failure leads to
     an HTTP boot over ethernet (never automatic: a cable without a
     working network would leave a real Wi-Fi node unbootable); keep
     the value name `ethernet`; re-run `walt-vpn-auto-enroll` through a
     `walt-net-service` request (that script is installed by the
     server), so that changing a `vpn.*` setting needs one reboot
     instead of two.
   - Done on 2026-12-11 (not pushed): renames to `vpn.wifi.ssid` and
     `vpn.wifi.psk`; opt-in fallback, finally named `vpn.fallback=ethernet`
     (EEPROM `WALT_VPN_FALLBACK`), armed only if eth0 has a carrier (else
     the console says the setting is ignored); `VPN_UPDATE` request of
     `walt-net-service` (one reboot after a `vpn.*` change). VPN features
     now also checked by `walt image clone`, `walt image build` (restores
     the previous image when refused; also checks node models now) and
     `walt advanced set-free-nodes-image`. Tested live: no-op update,
     switch to Wi-Fi, wrong SSID then fallback and remote fix, debian
     and alpine over Wi-Fi, no-cable case (USB-C power).
   - Done on 2026-12-14: rpi64-debian cloned under its real name and
     booted over Wi-Fi; rpi64-chirpstack booted over Wi-Fi on rpi5b-vpn
     (netifd leaves `wlan0` alone: radio0 disabled by
     `99_walt_disable_ap`; fallback armed; second boot from the SD cache
     OK), committed with the feature `wifi-boot`; rpi5b-vpn restored
     (`vpn.link=ethernet`, `vpn.fallback=none`, rpi64-openwrt, PoE).
   - Still to do for Wi-Fi:
     - the default rpi-5-b image on ibiza has no `walt.vpn.features`
       label: `walt node release` of a Wi-Fi node is refused until the
       default images include these features.


## 22. Raspberry Pi Compute Module 5 (CM5) nodes, with the VPN

Goal: the FeniX project (https://fenix.imag.fr/) plans to use CM5 modules
on its own base board as WalT nodes, instead of Raspberry Pi 5 boards;
the VPN boot is essential. We have CM5 dev kits (CM5 + IO board) for the
tests. State: plan only (2026-12-10), from the docs (not yet checked on
the hardware).

### Facts from the documentation (to verify on the dev kit)

- Same SoC (bcm2712) and bootloader family as the Pi 5 (`firmware-2712`
  EEPROM images, 2MB SPI flash, `/dev/spidev10.0`, blconfig nvmem alias
  in the shared dtsi): HTTP boot, signed boot and our EEPROM variables
  should work the same; no report found of HTTP/signed boot on a CM5.
  The rpi-eeprom-update service is disabled by default on CM5 (flashrom
  from Linux should still work); recovery is `rpiboot -d recovery5`
  (jumper nRPI_BOOT + USB-C), not the SD recovery archive. A base board
  must not pull EEPROM_nWP low (write protection). POWER_OFF_ON_HALT
  defaults to 1 on CM5.
- Linux model "Raspberry Pi Compute Module 5" (or "... 5 Lite"),
  compatible `raspberrypi,5-compute-module`, revision type 0x18 (0x1a
  for Lite). Device trees `bcm2712-rpi-cm5-cm5io.dtb`,
  `bcm2712-rpi-cm5l-cm5io.dtb` (and `-cm4io`), chosen by the firmware;
  a custom base board would use the cm5io one plus overlays, or
  `device_tree=`.
- Storage: eMMC variants boot from the eMMC (same controller as the Pi 5
  SD card, so probably `mmcblk0`; BOOT_ORDER code 1 = SD or eMMC); the
  IO board SD slot only works with a CM5 Lite.
- Ethernet: RP1 macb as on the Pi 5, PHY on the module. Wi-Fi (wireless
  variants): brcmfmac, firmware
  `brcmfmac43455-sdio.raspberrypi,5-compute-module.*`; internal antenna
  by default, `dtparam=ant2` for the external one.
- Power: the IO board has no PoE circuit (needs a PoE+ HAT+); USB-C
  otherwise. Our PoE power-cycle of nodes needs that HAT.

### Steps

1. **Dev kit discovery** (needs the hardware, and the user to wire it):
   capture the DHCP request of the bootloader (option 97: "RPi5"
   prefix as on the Pi 5? anything distinguishing a CM5?), boot
   rpi64-debian by TFTP, read `/proc/device-tree/model`, the revision,
   `mmcblk*`, the Wi-Fi firmware used, check flashrom on spidev10.0.
2. **Node model**: if DHCP cannot tell a CM5 from a Pi 5, keep the
   model `rpi-5-b` for CM5 nodes (same images, boot files, server code:
   `dhcpd.py` `_detect_type_and_model`, `vpn.py` and the `vpn-nodes`
   settings mask use `rpi-5-b`); otherwise add a model (e.g. `rpi-cm5`)
   everywhere `rpi-5-b` appears (server, image labels
   `walt.node.models`, env.py of walt-images, walt-node-boot).
3. **Model checks in scripts**: `check_rpi5` of `walt-vpn-tools` and of
   the server's `walt-vpn-auto-enroll` match `^Raspberry Pi 5`: accept
   the CM5 (better: test the `brcm,bcm2712` compatible). The v10
   enrollment script embedded in images stays unchanged (so CM5 needs
   a v11 server).
4. **Boot files**: check that each image ships the cm5 dtbs in
   `/boot/rpi-5-b` and `boot.img` (debian raspi-firmware, alpine
   linux-rpi, openwrt bcm2712 has them, chirpstack); walt-node-boot TFTP
   files (`tftp-static/copied_files` lists `bcm2712-rpi-5-b.dtb`) and
   the u-boot of the TFTP boot path (built for the Pi 5).
5. **Wi-Fi**: add the `raspberrypi,5-compute-module` firmware files
   (alpine copy in `customize.sh`, openwrt `WIFI_FILES`; the debian hook
   glob already matches); antenna choice (node setting later, if the
   base board needs the external antenna).
6. **SD cache on eMMC**: `WALT_VPN_SD_DEV` (`/dev/mmcblk0p1`) should
   still match; the FAT partition with the marker file must be written
   to the eMMC once (rpiboot mass-storage gadget, or from a running OS:
   to document in `vpn-boot.md`).
7. **EEPROM recovery and enrollment docs** for CM5 (rpiboot instead of
   the SD recovery archive), then live tests: TFTP boot, enrollment,
   VPN over ethernet, Wi-Fi, SD/eMMC cache.

## 23. VPN over eduroam (WPA2-Enterprise): not planned

Discussed on 2026-12-11; the user decided not to do it (for now).
Eduroam uses 802.1X (EAP-PEAP/MSCHAPv2 or EAP-TTLS/PAP): identity,
anonymous identity, password, CA certificate and server name of the
institution. Technically close to the PSK support (settings
`vpn.wifi.eap.*`, EEPROM variables, wpa_supplicant with EAP/TLS in the
initramfs, probably `wpad-mbedtls` instead of `wpad-basic-*` on OpenWrt,
CA certificate on the SD card, `tls_disable_time_checks=1` since the
clock is wrong in the initramfs without RTC battery; tests possible with
the internal EAP server of hostapd on honshu).

The blocker is the credentials: an eduroam account is personal, and any
user booting an image on the node can read the EEPROM. Idea of the user:
keep the credentials in the walt client config of each user, write them
to the node when it boots an image of this user, erase them otherwise.
Limits: a node on eduroam could only boot images of users having
credentials (otherwise it is lost); the switch goes through the OS and
then the initramfs (from the SD card) of the previous user's image,
which may capture the new credentials or skip the erase (user code, not
verifiable by the server). A switch through a trusted server-owned image
would reduce this, at the cost of much complexity. The simple option, if
ever needed: an institutional account dedicated to devices, configured
by the platform admin like the PSK.


## 24. RPi5 VPN nodes: boot over a cellular network (4G/5G)

Discussed and first tests on 2026-12-11. Naming decided: `vpn.link=cellular`
(4G and 5G use the same code), image VPN feature `cellular-boot`. Hats
available: Waveshare SIM7600E-H and SIM7600X (SIMCom), SB Components
PiTalk 4G (Quectel EG25-G). The SIM used for the first tests is the
user's phone SIM (low data limit: never download boot.img over cellular
until a dedicated SIM is available; PIN given in `ibiza:/tmp/pin.txt`,
never print or record it).

### Findings

- Power: powered by PoE, the Pi 5 limits its USB ports to 600 mA
  (`usb_max_current_enable=0`); the modem then resets at each
  transmission burst (PIN entry, registration, dial), with over-current
  messages in dmesg. With the official 27 W USB-C supply the limit is
  1.6 A and everything is stable. For PoE nodes: `usb_max_current_enable=1`
  in `config.txt` (if the PoE HAT can deliver it), or power the hat
  directly (GPIO 5V or a separate supply).
- SIM7600E-H (USB 1e0e:9001, QMI mode, factory setting): AT port
  `ttyUSB2` (or `ttyUSB3`), `wwan0` (qmi_wwan). Working method, AT only:
  PIN, `AT$QCRMCALL=1,1`, address from `AT+CGPADDR=1`, raw IP on wwan0
  (`/sys/class/net/wwan0/qmi/raw_ip`), address /32 and default route on
  wwan0. HTTP check of walt-milo.liglab.fr OK (Free, LTE). RNDIS mode
  (`AT+CUSBPIDSWITCH=9011,1,1`, usb0) fails to dial with this SIM (`NO
  CARRIER`, even with proper power): stay in QMI mode. Setting the APN
  `free` made the network reject the LTE attach (fallback to Orange 3G):
  keep the empty APN of context 1. The SIM needs its PIN after each
  modem start (store it in the EEPROM, or disable it on the SIM).
- ibiza is not reachable from the internet (lab setup): use
  walt-milo.liglab.fr (production, HTTP entrypoint check
  `/walt-vpn/server` returns `milo.imag.fr`) for reachability tests.
- PiTalk 4G (schematic in sbcshop/Pitalk_4G_HAT_Hardware): the module
  is powered from the header 5V; its USB-C port carries USB data (to a
  Pi USB-A port with a cable) and can power the board, but its CC pins
  are not connected, so C-to-C cables give no power (use A-to-C). PWRKEY
  is driven by header pin 16 (GPIO23, active high through a transistor),
  RESET by pin 18 (GPIO24); serial on pins 8/10 (1.8 V module lines,
  no answer from the Pi). `pinctrl set 23 op dh; sleep 1; pinctrl set
  23 op dl` starts the modem: USB 2c7c:0125 after ~15 s, `ttyUSB2` = AT,
  `wwan0`, `AT+QCFG="usbnet"` = 0 (QMI), firmware EG25GGBR07A08M2G. A
  press while the modem runs turns it off: check USB before pulsing.
  The physical button did not start it (unknown why).
- PiTalk last state: SIM unlocked, but no signal at all (`AT+CSQ` 99,99,
  "No Service"): check that the antenna is on the main (GSM SMA)
  connector. Its `AT+CGPADDR` output is quoted and dual-stack
  (`"0.0.0.0,0.0..."`, context 1 is `IPV4V6`): the test script must
  parse it (and should stop when the dial fails).

### Tests to do when the user is back

1. PiTalk: antenna on the main connector, registration, then the AT
   dial test (`AT$QCRMCALL=1,1` supported on Quectel?), HTTP check of
   walt-milo only.
2. Stacking: the PiTalk on the Pi header with the Waveshare hat (or the
   reverse): header pins used by each (PiTalk: 8, 10, 15, 16, 18, 5V;
   Waveshare: UART 8/10 when jumper 18 is on B, its PWRKEY pin), USB
   enumeration of both, which modem the initramfs picks.
3. SIM7600X (second Waveshare hat): same test as the SIM7600E-H.
4. Power: modem behaviour on PoE with `usb_max_current_enable=1` (and
   whether the PoE HAT supports it), or with the hat powered directly.
5. A modem reset during the boot (USB disconnect): the initramfs must
   wait for it and re-enter the PIN.
6. With a dedicated SIM later: full cellular boot (boot.img download
   time), lease of the tunnel over wwan0, data used per boot.

### Implementation plan (initramfs, after the tests)

Settings `vpn.link=cellular`, `vpn.cellular.apn` (empty by default),
`vpn.cellular.pin` (EEPROM, readable by users booting the node, like the
Wi-Fi key). Initramfs: drivers `option` and `qmi_wwan`; per-vendor table
(USB id, AT port, power-on method: none for Waveshare with jumper 19 on
PWR-3V3, GPIO23 pulse for the PiTalk), PIN, dial, address with
`AT+CGPADDR`, DNS with `AT+CGCONTRDP`, raw IP on wwan0. No qmicli, no
DHCP client needed.


## 25. walt server: failures of image feature scripts go unnoticed

**Found on 2026-12-14** (smoke tests of the rebuilt images on ibiza):
pc-x86-64-alpine, pc-x86-32-alpine and rpi64-alpine nodes booted over
NFS, not nbfs. On a Debian trixie server, systemd starts
walt-server-daemon with `PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin`.
Alpine keeps the busybox applets in `/bin`, so `activate-nbfs.sh` failed
with `ln: not found` in the image chroot. Debian images were not
affected, since their `/bin` is a symlink to `/usr/bin`.

**Done in walt-images** (commit "pc: activate nbfs when the server's PATH
lacks /bin", and the same fix in the rpi64-alpine script): the scripts
set their own PATH. The smoke tests now check that a node whose image
and server share an nbfs feature uses nbfs.

**Done in walt-python-packages** (commit "server: run image feature
scripts with /bin in PATH, report failures", on v11-fixes): the server
runs these scripts with a standard PATH, and reports a failure as an
error with the stderr of the script (the image is still mounted, without
the feature). The fix of the images is still needed for older servers.

## 26. rpi32-serial-monitor: hangs at the first boot after the image mount (rpi2b)

**Found on 2026-12-14**, cause found on 2026-12-15 with the serial
console of rpi2b (ibiza:/dev/ttyUSB0). Files: ibiza
/root/claude-work/rpi2b-serial-monitor-debug/ (serial logs, NFS capture
of a failed boot).

- Symptom: on rpi2b, the first boot of the new rpi32-serial-monitor image
  after the server mounts it reaches graphical.target having started
  almost nothing (no udevd, networking, ssh, walt-logs, getty), so the
  node never reports "booted" and gets hard-rebooted, which then works.
  6 failures out of 6 with a cold mount.
- Cause: the server exports the image mount (overlayfs with
  nfs_export=on). When knfsd encodes the file handle of a directory that
  only exists in a lower layer, overlayfs copies it up (with its
  ancestors) into the upper layer. This happens while the node lists the
  directories: at 10:04:59, during the boot, ~70 directories including
  /usr/lib/systemd/system got copied up. Their ctime changes during the
  listing, and the NFS client of the node (kernel 6.18) gets a truncated
  listing: with systemd.log_level=debug, systemd found 87 of the 275
  units of /usr/lib/systemd/system and 6 of the 32 entries of
  /etc/systemd/system, although the NFS replies were complete. Missing
  from its path cache, multi-user.target.wants and sysinit.target.wants
  are ignored.
- Reads on the server do not trigger the copy-ups (ls -l on the mount);
  an NFS mount on the server does (the "warm" boots that worked), and so
  does name_to_handle_at() on each directory of the mount: 4204
  directories, 834 copied up in 0.17 s. With this done right after the
  mount, rpi2b booted at the first try 2 times out of 2.
- Mount options do not help while the overlay has an upper layer
  (tested: redirect_dir=nofollow, xino=on, ro overlay, ro bind mount;
  metacopy is incompatible with nfs_export). Only an overlay without
  upper layer never copies up, but node-rw mounts need one.
- Fix (walt-python-packages, commit "server: encode dir file handles
  right after nfs_export mounts", in v11 at tag future-v11, pushed on
  2026-12-15): after each mount with nfs_export=on (image_mount,
  node_rw_mount), encode the file handle of every directory. rpi2b boots
  at the first try (3 times out of 3).

## 27. rpi32-alpine does not boot on the Raspberry Pi 3B+

**Found on 2026-12-14** (smoke tests), fixed on 2026-12-15 (commit "alpine:
wait for the network link before mounting the root").

- u-boot loaded the FIT image, then the node rebooted in a loop. With the
  serial console: the initramfs ran `mount -t nfs ...` right after setting
  the static IP address (`ip=` given by u-boot), and the mount failed
  ("Host is unreachable"): the gigabit chip of the 3B+ (lan78xx) gets its
  link about 10 s later. Alpine's init still printed "Mounting root: ok.",
  then switch_root failed on the empty /sysroot ("Kernel panic ...
  Attempted to kill init!", reboot after 15 s). rpi64-alpine was not
  affected: with `ip=dhcp`, udhcpc waits for the link. Neither was the
  rpi2b (100 Mbit/s chip, link ready in time).
- Fix: `mount.walt` waits for the carrier of the interface (at most 30 s)
  after a static IP configuration. Tested: rpi3bp boots at the first try.
- Serial console of a 3B+ (ibiza:/dev/ttyUSB0 while connected to rpi3bp):
  with the default `enable_uart=1`, the mini UART output is garbled at
  115200 baud. In the image's `config.txt`, `dtoverlay=disable-bt` gives a
  readable console (PL011 UART) for the firmware, u-boot and the kernel
  (the kernel gets the firmware's device tree: `u-boot:preserve_dtb`).
  To see the initramfs messages, `console=serial0,115200` must come last
  in `cmdline.txt` (`/dev/console` is the last `console=`; it is `tty1` by
  default).
