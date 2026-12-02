# Checks of the images which restrict sshd to the walt network
# (rpi64-debian, rpi64-alpine; see base/common/rpi5-vpn/README.md).

check "sshd listen addresses written at boot" \
      "cat /run/walt-sshd-listen-address.conf | tr '\n' ' '"
# no listening socket on port 22 (0x0016) bound to all addresses, in
# /proc/net/tcp or /proc/net/tcp6 (state 0A is LISTEN)
check "sshd not listening on all addresses" \
      "! cat /proc/net/tcp /proc/net/tcp6 2>/dev/null | \
         awk '\$4 == \"0A\" { print \$2 }' | \
         grep -E '^0+:0016\$'"
