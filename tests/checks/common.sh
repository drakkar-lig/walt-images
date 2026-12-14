# Generic checks, run on the node by tests/smoke.sh.
# This is a POSIX sh script (it must work on debian, alpine, openwrt and
# freebsd).
# Variable SMOKE_NETSETUP is set by tests/smoke.sh (LAN or NAT).
# Image-specific checks (tests/checks/<image>.sh) are appended to this
# script, so they can use the functions below. They must not print
# END-OF-CHECKS, this is done by smoke_end.

smoke_pass() { echo "PASS  $*"; }
smoke_fail() { echo "FAIL  $*"; }
smoke_info() { echo "INFO  $*"; }

# usage: check <description> <shell-command>
# the check passes if the command succeeds; the first line of its output
# is displayed.
check() {
    _desc="$1"
    _out="$(sh -c "$2" 2>&1)" && _ok=1 || _ok=0
    _line="$(echo "$_out" | head -n 1)"
    if [ "$_ok" = 1 ]
    then
        smoke_pass "$_desc${_line:+: $_line}"
    else
        smoke_fail "$_desc${_line:+: $_line}"
    fi
}

smoke_end() {
    echo "END-OF-CHECKS"
}
trap smoke_end EXIT

if [ -f /etc/os-release ]
then
    . /etc/os-release
    smoke_info "os: $PRETTY_NAME"
fi
smoke_info "kernel: $(uname -rm)"

# mounted filesystems, in fstab format (freebsd has no /proc/mounts)
smoke_mounts() {
    if [ -r /proc/mounts ]
    then
        cat /proc/mounts
    else
        mount -p
    fi
}

# network root filesystem (nfs or nbfs, possibly below an overlay)
SMOKE_NETFS="$(smoke_mounts | \
    awk '$3 ~ /^(nfs|nfs4|nbfs|fuse\.nbfs)$/ { print $1 " on " $2 " (" $3 ")"; exit }')"
check "network root filesystem" "[ -n '$SMOKE_NETFS' ] && echo '$SMOKE_NETFS'"

# if the image and the server share an nbfs feature, the server ran the
# activation script of the image (see /etc/walt/image.spec), and the
# node must use nbfs: NFS would mean this script failed.
smoke_nbfs_feature() {
    [ -f /etc/walt/image.spec ] && [ -f /etc/walt/server.spec ] || return 1
    for feature in $(grep -o '"nbfs-[0-9]*"' /etc/walt/image.spec)
    do
        grep -q "$feature" /etc/walt/server.spec && return 0
    done
    return 1
}
if smoke_nbfs_feature
then
    check "nbfs activated (feature of the image and server)" \
        "echo '$SMOKE_NETFS' | grep -q nbfs && echo '$SMOKE_NETFS'"
fi

# images with the nbfs kernel client (DKMS sources) must use it on nbfs
if ls -d /usr/src/nbfs-* >/dev/null 2>&1 && echo "$SMOKE_NETFS" | grep -q nbfs
then
    check "nbfs kernel client" \
        "echo '$SMOKE_NETFS' | grep -q '(nbfs)' && grep '^nbfs ' /proc/modules"
    # a lost connection reboots the node (see scripts/walt)
    check "nbfs errors=panic" \
        "awk '\$3 == \"nbfs\" { print \$4 }' /proc/mounts | grep -o 'errors=panic'"
fi

# walt server
SMOKE_SERVER="$(echo "$SMOKE_NETFS" | sed -n 's/^\([0-9.]*\):.*/\1/p')"
if [ -z "$SMOKE_SERVER" ] && [ -r /proc/cmdline ]
then
    SMOKE_SERVER="$(tr ' ' '\n' < /proc/cmdline | \
                    sed -n 's/^walt.server.ip=//p')"
fi
if [ -z "$SMOKE_SERVER" ] && [ -r /bin/walt-env ]
then
    SMOKE_SERVER="$(. /bin/walt-env; echo "$walt_server_ip")"
fi
# ping timeout: -W is in milliseconds on freebsd, which uses -t instead
if [ "$(uname -s)" = "FreeBSD" ]
then
    SMOKE_PING_TIMEOUT="-t 2"
else
    SMOKE_PING_TIMEOUT="-W 2"
fi
check "walt server ping" "[ -n '$SMOKE_SERVER' ] && \
            ping -c 1 $SMOKE_PING_TIMEOUT '$SMOKE_SERVER' >/dev/null && \
            echo '$SMOKE_SERVER'"

# the clock is synchronized with the server at bootup
check "clock" "[ \$(date +%Y) -ge 2025 ] && date"

# systemd units
if command -v systemctl >/dev/null
then
    # wait for the end of the startup (k3s, for instance, takes a while),
    # so that the next checks see the final state of the units
    check "systemd state" "timeout 300 systemctl is-system-running --wait; true"
    check "no failed systemd unit" \
        "failed=\"\$(systemctl list-units --failed --plain --no-legend | \
                     awk '{ print \$1 }' | tr '\n' ' ')\"; \
         [ -z \"\$failed\" ] || { echo \"\$failed\"; false; }"
fi

# ptpd (debian images): it must run on the interface used to reach the
# walt server, except on VPN nodes (walt-vpn interface), where the unit
# is skipped.
if [ -x /usr/bin/walt-ptpd ]
then
    if [ -e /sys/class/net/walt-vpn ]
    then
        check "ptpd not started (VPN node)" \
            "! systemctl is-active ptpd && \
             systemctl show -p ConditionResult ptpd"
    else
        SMOKE_PTP_IFACE="$(ip route get "$SMOKE_SERVER" 2>/dev/null | \
                           sed -n 's/.* dev \([^ ]*\).*/\1/p')"
        check "ptpd on interface $SMOKE_PTP_IFACE" \
            "[ -n '$SMOKE_PTP_IFACE' ] && \
             args=\"\$(ps -o args= -C ptpd)\" && echo \"\$args\" && \
             echo \"\$args\" | grep -q -- ' -i $SMOKE_PTP_IFACE\$'"
    fi
fi

# openwrt: the walt-net device must be in the walt firewall zone
if [ -f /etc/openwrt_release ]
then
    check "openwrt firewall zone walt" "uci -q get firewall.walt.device"
fi

# internet access (if the node has netsetup=NAT)
if [ "$SMOKE_NETSETUP" = "NAT" ]
then
    if command -v apt-get >/dev/null
    then
        check "apt-get update" "apt-get update -qq && echo ok"
    elif command -v apk >/dev/null
    then
        check "apk update" "apk update -q && echo ok"
    elif command -v opkg >/dev/null
    then
        check "opkg update" "opkg update >/dev/null && echo ok"
    fi
else
    smoke_info "netsetup is not NAT: internet access not checked"
fi
